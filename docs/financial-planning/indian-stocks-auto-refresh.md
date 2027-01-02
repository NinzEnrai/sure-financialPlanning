# Automatic Indian stock import and monthly refresh

**Research date:** 2026-11-28. **Status:** research and implementation plan only — no
application code, routes, locales, migrations or tests were changed for this document.
**Owner's question:** "My Indian stocks should be added automatically and refreshed once a
month." This document answers how that works today, what is missing, and the smallest
honest way to get there.

> **Read this first (plain language).**
>
> 1. **Today the only automatic route into the app is Zerodha**, through the existing
>    Kite Connect integration. It imports your shares (NSE/BSE) and your Zerodha Coin
>    mutual funds, and it also anchors the account balance.
> 2. **Prices already refresh by themselves every weekday** — Yahoo Finance for shares
>    (<code>.NS</code> / <code>.BO</code>) and AMFI NAV (through the free mfapi.in
>    service) for mutual funds. This part needs no login.
> 3. **The one manual step is the Zerodha login.** Zerodha's API deliberately expires the
>    session every morning at 6 AM IST and does not give personal apps a long-lived
>    token. There is no legitimate way to make Zerodha holdings refresh with zero human
>    steps. One login per month is the deal the project already made, and it is enough
>    for a monthly refresh.
> 4. **Recommendation: keep Zerodha and make the monthly login a one-click, reminded
>    routine.** Everything else (prices, FX, balances, charts) stays automatic. If you
>    want truly zero-touch, the only verified official option is Upstox's one-year,
>    read-only Analytics Token — but that means a new broker account and a static IP, so
>    it is an optional upgrade, not the default.
> 5. **Fallback if a month is missed or the portfolio moves broker:** import a statement
>    or CSV (Zerodha Console tradebook / holdings report, or another broker's trade file)
>    into a manual investment account. Prices still refresh automatically. The app
>    already supports most of this today through the trades CSV import; a dedicated
>    holdings import is a small addition.
>
> The one-time owner steps are at the end: section 6.

---

## 0. Contents

- [1. What happens today (verified in code)](#1-what-happens-today-verified-in-code)
- [2. The gap for an Indian individual investor](#2-the-gap-for-an-indian-individual-investor)
- [3. Options compared](#3-options-compared)
- [4. Recommendation](#4-recommendation)
- [5. Implementation plan](#5-implementation-plan)
- [6. One-time manual steps for the owner](#6-one-time-manual-steps-for-the-owner)
- [7. Verification, sources and caveats](#7-verification-sources-and-caveats)

---

## 1. What happens today (verified in code)

### 1.1 Zerodha Kite Connect — the only automatic holdings import

The fork already contains a complete, production-verified Zerodha integration. It is the
tenth investment provider in **Settings → Providers** and follows the same item → account
→ holdings shape as SnapTrade, with one important difference: the app-level credentials
live in the environment, and the user still has to complete Zerodha's login.

| Step | What happens | Code |
| --- | --- | --- |
| Credentials | <code>KITE_API_KEY</code> / <code>KITE_API_SECRET</code> are read from the environment and never stored in the database, so a database backup cannot leak them | [app/models/kite_item.rb](../../app/models/kite_item.rb) |
| Login | The settings panel sends the browser to Zerodha; Zerodha redirects to <code>/kite/callback?request_token=…</code>; the app exchanges it (SHA-256 checksum) for a one-day <code>access_token</code>, stored encrypted with an expiry of end-of-day IST | [provider/kite/authenticator.rb](../../app/models/provider/kite/authenticator.rb), [kite/callbacks_controller.rb](../../app/controllers/kite/callbacks_controller.rb) |
| Account provisioning | On first connect the callback creates two Investment accounts — "Zerodha Equity" and "Zerodha Coin (Mutual Funds)" — linked through the polymorphic <code>account_providers</code> join | [kite/callbacks_controller.rb](../../app/controllers/kite/callbacks_controller.rb), [kite_account.rb](../../app/models/kite_account.rb) |
| Sync | The login enqueues <code>Kite::SyncPortfolioJob</code>; <code>KiteItem::Importer</code> runs holdings → today's trades → mutual funds → balance anchors → account syncs | [kite_item/importer.rb](../../app/models/kite_item/importer.rb), [jobs/kite/sync_portfolio_job.rb](../../app/jobs/kite/sync_portfolio_job.rb) |
| Equity holdings | <code>GET /portfolio/holdings</code> plus net <code>/portfolio/positions</code>; one <code>holdings</code> row per security per day with quantity, last price, amount and per-share cost basis; sold-out positions are skipped | [provider/kite/holdings_sync.rb](../../app/models/provider/kite/holdings_sync.rb) |
| Mutual funds | <code>GET /mf/holdings</code>; Zerodha identifies a fund by ISIN, so the app resolves it to an AMFI scheme code, stores that as the security ticker, and marks the fund for mfapi NAVs | [provider/kite/mutual_fund_sync.rb](../../app/models/provider/kite/mutual_fund_sync.rb), [amfi_scheme_index.rb](../../app/models/amfi_scheme_index.rb) |
| Trades | <code>GET /trades</code> — **only the current day's executed trades** — turned into <code>Trade</code> + <code>Entry</code> rows so the ledger and cost basis move | [provider/kite/trade_importer.rb](../../app/models/provider/kite/trade_importer.rb) |
| Balance | A linked Investment account's balance is derived, not stored, so the sync writes a balance anchor of holdings value + Zerodha cash, then schedules the normal account sync | [provider/kite/balance_sync.rb](../../app/models/provider/kite/balance_sync.rb) |
| Unlink | Disconnecting removes provider links but deliberately keeps the historical holdings (the broker reports snapshots, not a transfer ledger) | [kite_item/unlinking.rb](../../app/models/kite_item/unlinking.rb), [provider/kite_adapter.rb](../../app/models/provider/kite_adapter.rb) |

Securities created by the Kite sync look like this:

| Field | Equity | Mutual fund |
| --- | --- | --- |
| <code>ticker</code> | NSE/BSE trading symbol, e.g. <code>RELIANCE</code> | AMFI scheme code, e.g. <code>149892</code> (falls back to the ISIN if AMFI cannot be resolved) |
| <code>exchange_operating_mic</code> | <code>XNSE</code> (NSE) or <code>XBOM</code> (BSE) | <code>XBOM</code> (a placeholder; not an exchange quote) |
| <code>country_code</code> | <code>IN</code> | <code>IN</code> |
| <code>price_provider</code> | <code>yahoo_finance</code> | <code>mfapi</code> |
| Other | <code>isin</code> copied from Zerodha | <code>amfi_scheme_code</code>, <code>is_mutual_fund = true</code> |

Rights entitlements (symbols like <code>OLAELEC-RE-BE</code>) are marked offline rather
than being sent to Yahoo forever ([holdings_sync.rb](../../app/models/provider/kite/holdings_sync.rb)).

### 1.2 Manual ways to add Indian stocks (already supported)

These are not automatic, but they are real and worth knowing before adding new code:

1. **Buy/sell form** — **Accounts → Investment account → New trade** opens a security
   combobox backed by the enabled price providers. With Yahoo Finance enabled, typing
   <code>RELIANCE</code> finds the NSE/BSE listing, and the trade is dated and priced in
   INR. The combobox passes <code>Current.family.country</code> so results for your
   country rank first ([trades/_form.html.erb](../../app/views/trades/_form.html.erb),
   [securities_controller.rb](../../app/controllers/securities_controller.rb)).
2. **Trades CSV import** — the generic importer accepts
   <code>date,ticker,exchange_operating_mic,currency,qty,price,name</code> and creates
   trades; holdings are then materialized from the trades
   ([trade_import.rb](../../app/models/trade_import.rb)). A manual (unlinked) Investment
   account keeps its history this way.
3. **Zerodha Console tradebook** — a one-time CSV upload on the financial-planning **tax
   readiness** card turns Console's full trade history into trades with purchase dates, so
   FIFO lots and capital-gains estimates become possible
   ([console_tradebook.rb](../../app/models/portfolio/console_tradebook.rb)). It
   deliberately does not create securities: run the Kite sync first, otherwise unknown
   symbols are reported, not invented.
4. **There is no direct holdings-snapshot import.** Holdings are produced either by a
   provider snapshot (Kite) or calculated from trades by
   [Holding::Materializer](../../app/models/holding/materializer.rb) (forward from trades
   for manual accounts, reverse from a provider snapshot for linked accounts).

### 1.3 How prices refresh today

The price layer is already automatic and India-aware. It does not depend on the Zerodha
session.

| Job | Cadence | What it does |
| --- | --- | --- |
| <code>ImportMarketDataJob</code>, scheduled dynamically by [MarketDataScheduler](../../app/services/market_data_scheduler.rb) | Mon–Fri at 22:00 UTC by default (03:30 IST), configurable in **Settings → Self-hosting** | <code>MarketDataImporter</code> finds the price windows every account with holdings/trades needs, calls each security's provider, gap-fills and upserts daily closes; also imports FX rates ([market_data_importer.rb](../../app/models/market_data_importer.rb)) |
| <code>MarketDataHistoryBackfillJob</code> | Daily 19:30 UTC (01:00 IST), 3 securities per night | Tops up 24 months of history for the securities with the shallowest series; Yahoo throttles hard from one IP ([config/schedule.yml](../../config/schedule.yml)) |
| Account sync | Nightly family sync + on demand | <code>Account::MarketDataImporter</code> complements the global job with the exact prices/FX that account needs ([account/market_data_importer.rb](../../app/models/account/market_data_importer.rb)) |
| <code>SecurityHealthCheckJob</code> | Mon–Fri | Flags provider/security problems ([config/schedule.yml](../../config/schedule.yml)) |

How a security is priced:

- **Shares** use [Provider::YahooFinance](../../app/models/provider/yahoo_finance.rb). Its
  <code>EXCHANGE_CONFIG</code> maps <code>XNSE → .NS</code> and <code>XBOM → .BO</code>,
  defaults the currency to INR, and de-duplicates NSE/BSE dual listings in favour of NSE.
  A security with no explicit provider but <code>country_code == "IN"</code> infers
  <code>yahoo_finance</code> ([security/provided.rb](../../app/models/security/provided.rb)).
- **Mutual funds** use [Provider::Mfapi](../../app/models/provider/mfapi.rb) — a free,
  keyless, third-party JSON mirror of AMFI data. The AMFI scheme code is the ticker; the
  ISIN-to-code mapping is built from AMFI's official daily file
  ([amfi_scheme_index.rb](../../app/models/amfi_scheme_index.rb)).
- **FX** comes from the configured exchange-rate provider (production uses Frankfurter
  per PROJECT_DETAILS; Yahoo is the alternative). If the family currency is INR and the
  account is INR, no conversion is needed.
- Prices are stored in [Security::Price](../../app/models/security/price.rb); the importer
  marks weekend/LOCF-filled rows provisional so the next weekday corrects them.

**Zerodha's own cadence.** The Kite jobs are registered at Sidekiq boot by
[Kite::SyncScheduler](../../app/services/kite/sync_scheduler.rb):

| Job | Cron | Meaning |
| --- | --- | --- |
| <code>Kite::BulkSyncSchedulerJob</code> | <code>*/20 * * * *</code> | tries every syncable Kite item every 20 minutes |
| <code>Kite::CheckTokenExpiryJob</code> | <code>*/15 * * * *</code> | flips items whose token has expired into <code>requires_update</code> so the UI can show reconnect |

<code>KiteItem.syncable</code> only returns items with a live token, so once the daily
session expires the 20-minute job becomes a no-op. The code comment in
[check_token_expiry_job.rb](../../app/jobs/kite/check_token_expiry_job.rb) literally says
"Hook into whatever notification system Sure already has here" — there is currently no
reminder, no email, and no in-app notice beyond the provider panel.

Kite is deliberately not <code>Syncable</code>: it does not participate in the nightly
family sync, only in its own cron ([kite_item.rb](../../app/models/kite_item.rb)).

### 1.4 What the live demo shows (evidence of the configuration gap)

Checked read-only with <code>bin/rails runner</code> on the demo database:

- Family currency is <code>USD</code>, country is the schema default <code>US</code>;
  3 securities, all US, 3,303 holdings; **0 Kite items** and **0 Kite accounts**.
- <code>Setting.enabled_securities_providers == ["twelve_data"]</code>, and no Twelve Data
  key is configured, so <code>Security.providers</code> is empty and the daily price job
  would skip everything (it logs a warning and returns).
- The default from [.env.example](../../.env.example) is the singular
  <code>SECURITIES_PROVIDER=yahoo_finance</code>. That enables Yahoo but **not MFAPI**, so
  a Zerodha Coin fund gets <code>price_provider = "mfapi"</code> and then
  <code>Security#price_data_provider</code> returns <code>nil</code> (an assigned provider
  that is not enabled is skipped, never silently swapped) — the fund simply stops getting
  NAVs. Production notes in PROJECT_DETAILS.md say it is set to the plural
  <code>yahoo_finance,mfapi</code>; the example file has not caught up.
- <code>ImportMarketDataJob</code> returns immediately when <code>Rails.env.development?</code>,
  so the development demo never refreshes prices from cron at all
  ([import_market_data_job.rb](../../app/jobs/import_market_data_job.rb)).

**Conclusion:** Indian stocks work today only after the owner (a) sets family
country/currency sensibly, (b) enables Yahoo **and** MFAPI, and (c) completes the Zerodha
login. That is configuration, not missing code — except the missing monthly reminder.

---

## 2. The gap for an Indian individual investor

| Requirement | Today | Gap | How much it matters |
| --- | --- | --- | --- |
| "My holdings are added automatically" | Zerodha only; one login per month; other brokers not supported | No other broker provider; no statement/holdings import; login not scheduled or reminded | **High** — it is the owner's actual ask |
| "Refreshed once a month" | Prices daily/weekdays; holdings only when the Zerodha session is live | No reminder when holdings are stale; no "last refreshed" date; panel wording says "reconnect daily", which conflicts with the agreed monthly pace | **High** — easy fix, high trust value |
| Purchase dates / tax lots | Zerodha <code>/trades</code> returns only today; Console tradebook CSV is a manual one-time import | No automatic historical trades; Console export is manual | Medium (tax layer, not valuation) |
| Indian securities priced correctly | Yahoo <code>.NS/.BO</code> + MFAPI/AMFI, both implemented | Providers are not enabled by default in the example config; MFAPI is unofficial; Yahoo is unofficial and quota-limited; no official AMFI NAV provider | **High** if misconfigured — the portfolio silently freezes |
| Statement / CAS / contract-note import | PDF import extracts bank and credit-card transactions only | No holdings/positions import; <code>investment_statement</code> and <code>contract</code> are recognised document types but never parsed; no password-protected PDF support; no email-attachment ingestion; no equity ISIN-to-symbol index | Medium — the natural fallback |
| Other Indian brokers | None integrated | Upstox/Angel One/Dhan/Groww/Breeze all need a new provider | Medium (only if the owner moves) |
| Zero-touch refresh | Impossible with Zerodha by design | Kite token dies at 6 AM IST; personal apps get no refresh token; automating the web login violates terms | **High** expectation-management item |

### 2.1 Why Zerodha cannot be zero-touch (verified)

From Zerodha's official Kite Connect v3 user documentation (fetched 2026-11-28): the
<code>access_token</code> "will expire at 6 AM on the next day (regulatory requirement)",
and a <code>refresh_token</code> is "only available to certain approved platforms". A
personal Kite Connect app — which is what this self-hosted deployment is — does not get
one. Zerodha's support pages confirm the **Personal** plan is free for the account APIs
used here (holdings, positions, funds) and that live/historical market data is the paid
Connect plan (₹500/month), which this app does not need because prices come from
Yahoo/AMFI.

Automating the Zerodha web login (storing the trading password + TOTP seed and posting the
login form) is exactly the kind of scraping the task rules out: it breaches broker terms,
defeats 2FA, and would make one bug in the app a trading-account compromise. **Do not do
it.**

### 2.2 Why "monthly" makes the price layer look stale

The app's daily price refresh is better than monthly and costs nothing, so it should be
kept. The owner's "monthly refresh" should be interpreted as **the holdings snapshot**
(what changed hands, new positions, sold positions) — prices, FX and balances are already
daily. If the monthly login is skipped, old holdings keep yesterday's prices but a new
purchase or a full sale will not appear until the next login. That is the failure the
reminder is meant to prevent.

### 2.3 A subtle trap if you try to patch a skipped sync with trades

The reverse calculator for linked accounts assumes the provider snapshot is today's
position and walks backwards undoing trades. It does not carry trades forward past an old
snapshot ([reverse_calculator.rb](../../app/models/holding/reverse_calculator.rb)). So
importing today's trade into the **Kite-linked** account after a missed sync will not add
today's position; the next Kite sync will. A fallback must target a **manual** (unlinked)
account, or wait for the login. This is a design constraint, not a bug to "just fix"
casually.

---

## 3. Options compared

### (a) Extend the existing Zerodha Kite Connect sync

**What it is:** keep the verified integration, add a monthly resync workflow: a reminder
when holdings are stale, a visible "last refreshed" date, and a one-click "Refresh now"
button after the monthly login. Everything else stays as it is.

| | |
| --- | --- |
| Auth | Kite Connect app (Personal plan, free), env <code>KITE_API_KEY</code>/<code>KITE_API_SECRET</code>, daily browser login |
| Token life | Until 6 AM IST next day; no refresh token for personal apps |
| Manual work | One login per month (~1 minute), plus initial app registration |
| Cost | Free for holdings/positions; no data subscription needed |
| Effort | **Small** — 1–2 days including tests |
| Risk | Low: existing production path, no new credentials, no new licence, no ToS question |
| Limitation | Not unattended; no historical trades (Console CSV is still the one-time fix) |
| Legal | Official API, personal use. Do not automate the web login or scrape |

### (b) Other Indian brokers with official APIs

All five below are official broker APIs; none needs a paid aggregator. The deciding column
is how long a token lasts without a human.

| Broker | Official API | Auth | Read-only holdings token life | Fully unattended? | Static IP | Holdings endpoint | Cost |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Upstox** | Developer API v2 | OAuth 2.0, or Analytics Token generated from the Developer Apps page | OAuth token until 03:30 IST next day. **Analytics Token: 1 year**, read-only | **Yes**, with the Analytics Token plus a whitelisted static IP for Portfolio APIs (effective 6 Jun 2026) | Yes for Portfolio/User APIs with the Analytics Token; not for market data | <code>GET https://api.upstox.com/v2/portfolio/long-term-holdings</code> (plus a Mutual Fund holdings API) | Free |
| **Angel One SmartAPI** | SmartAPI | Client code + PIN + TOTP (programmatic login); refresh token can mint a new JWT | JWT 24–28 h (previously flushed 5 AM); refresh-token renewal supported | Only by storing the trading PIN and TOTP secret on the server | Static IP keys live; enforced on order APIs, old flow still supported temporarily | <code>/rest/secure/angelbroking/portfolio/v1/getHolding</code> and <code>getAllHolding</code> | Free |
| **Dhan** | DhanHQ API v2 | Access token from web (24 h); API key/secret valid 12 months plus one browser consent; or client ID + PIN + TOTP | 24 h; <code>GET /v2/RenewToken</code> extends an active token; TOTP login can mint a fresh one | Yes with the TOTP flow (stores PIN + TOTP seed); the API-key flow still needs a daily login session | Required for order APIs; data APIs generally not | <code>GET https://api.dhan.co/v2/holdings</code> | Free |
| **Groww** | Groww Trading API (official, 2026) | Access token (expires daily 6 AM), or API key/secret or TOTP flow that requires daily approval on the Groww Cloud API Keys page | About 1 day | No — daily portal approval | Check Groww's docs (broker rules) | Portfolio/holdings APIs in the Groww docs | Free |
| **ICICI Direct Breeze** | Breeze API (official, free) | API key + secret + browser session token | About 1 day | No — browser session daily | Check Breeze docs (broker rules) | Breeze portfolio APIs | Free |

**Analysis**

- **Upstox is the standout for this requirement.** Its Analytics Token is valid for one
  year, read-only, needs no redirect, and since 6 June 2026 unlocks Portfolio APIs
  (including holdings) when the calling server's static IP is whitelisted. That is the only
  official Indian brokerage path we verified that gives true zero-touch holdings refresh
  without storing a trading password. Costs: a new Upstox account (if the owner does not
  have one), a static IP (home broadband may need an ISP request or a VPS), and a new
  provider integration.
- **Angel One and Dhan** can be automated, but only by storing the brokerage PIN and TOTP
  seed on the server. Those same credentials can place trades; a server compromise becomes
  a trading-account compromise. That is a big security downgrade for a personal finance app
  and should not be the default.
- **Groww and ICICI Direct Breeze** are official but still require a human daily. They do
  not solve "automatic".
- **None of these should be screen-scraped.** Groww's website and ICICI Direct's website
  are not APIs; automating their web login breaches their terms and exposes the trading
  account. Use only the official APIs.

### (c) Monthly statement / CAS / contract-note import through the existing pipeline

What exists:

- [Import](../../app/models/import.rb) supports CSV-based imports (Transaction, Trade,
  Account, etc.) and [PdfImport](../../app/models/pdf_import.rb) for PDF documents.
- <code>PdfImport</code> extracts transactions only: <code>statement_with_transactions?</code>
  accepts <code>bank_statement</code> and <code>credit_card_statement</code>.
  <code>investment_statement</code> and <code>contract</code> are in
  <code>DOCUMENT_TYPES</code> but have no extraction path and no row model.
- Uploaded statements go through [AccountStatement](../../app/models/account_statement.rb),
  which accepts .pdf, .csv and .xlsx; structured imports only read CSV text
  (<code>raw_file_str</code>). XLSX currently goes to the document/RAG store, not to a
  structured import.
- There is no password field for PDFs and no email-attachment ingestion. The new bank-alert
  mailbox feature (<code>BankAlert::ImapClient</code> / <code>BankAlertMailbox</code>) polls
  IMAP and reads text bodies only, so it is a useful base but not yet a statement importer.

Sources and their shape:

| Source | What it contains | Cadence | Import difficulty |
| --- | --- | --- | --- |
| **Zerodha Console → Holdings report** | Demat holdings: symbol, ISIN, quantity, average cost, LTP | On demand (XLSX; open in Excel and Save as CSV, because structured imports are CSV) | Small if CSV; medium if XLSX parsing is added |
| **Zerodha Console → Tradebook** | Every buy/sell with date, symbol, ISIN, quantity, price | On demand (CSV) | **Already implemented** as <code>Portfolio::ConsoleTradebook</code> (requires securities to exist first) |
| **CDSL / NSDL CAS** (Consolidated Account Statement) | Demat holdings across all depositories plus mutual-fund units across AMCs, in one document | Monthly if there was a transaction; half-yearly if there was none (SEBI-revised timelines effective 14 May 2025); email is the default delivery mode | High: PDF (usually password-protected with the first holder's PAN in capitals, or a CAMS/KFintech password), multi-section layout, needs an equity ISIN-to-symbol mapping |
| **CAMS / KFintech MF CAS** | Mutual-fund folios only | Monthly if transactions, else annual/half-yearly | Medium (MF ISIN to AMFI scheme code already exists) |
| **Contract notes** | One PDF per executed trade, emailed by the broker | Per trade | Medium, but it only covers new trades — it cannot bootstrap existing holdings |

Effort ladder:

- **(c0) No new code:** for a broker without an official provider, keep a manual Investment
  account and import a trades CSV via the existing importer (symbol, qty, price, date,
  INR). Prices then refresh automatically. This is usable today.
- **(c1) Small:** <code>HoldingsImport</code> — a CSV import that writes holdings snapshots
  (symbol/ISIN, qty, average cost, price, date) into a manual account. Useful when the
  owner only has a holdings report and no trade history.
- **(c2) Medium:** <code>InvestmentStatementImport</code> for PDF holdings / MF CAS,
  reusing the existing LLM PDF extraction pattern (schema + prompt) and adding password
  support.
- **(c3) Removed 2027-01-02:** IMAP attachment ingestion on top of the bank-alert
  mailbox base was removed by owner decision; automatic monthly statement emails
  are no longer ingested (`PROJECT_DETAILS.md` §51). Manual statement uploads remain.

**Verdict:** the right **fallback**, not the primary path. It is broker-agnostic and covers
months when the login is skipped, but it is manual by default, CAS is not guaranteed
monthly for a passive investor, and PDF parsing is the most fragile work in this list.

### (d) AMFI NAV + Yahoo .NS/.BO refresh for securities already recorded

This is already built and is the price layer that stays regardless of which holdings path
is chosen. What is missing is configuration and resilience, not a new idea:

| Needed change | Why |
| --- | --- |
| Enable **both** Yahoo Finance and MFAPI (Settings → Self-hosting, or <code>SECURITIES_PROVIDERS=yahoo_finance,mfapi</code>) | Today the example env enables only Yahoo, so Coin funds import but never price |
| Add an official **AMFI NAVAll** importer/provider | mfapi.in is a free third-party mirror, not AMFI; direct AMFI ingestion removes a third-party dependency (AMFI's file is official and free) |
| A monthly "full refresh" pass with <code>clear_cache: true</code> | Daily incremental sync is enough for normal prices; a monthly full pass repairs provisional/LOCF rows and gaps after a provider outage |
| Keep the 3-securities-per-night history backfill | Yahoo throttles hard; a full history sync cannot succeed in one run |
| Keep development-mode behaviour documented | <code>ImportMarketDataJob</code> is a no-op in development; demos need a manual runner |

Cost: free. **ToS caveat:** Yahoo's public endpoints are not an officially licensed data API
(the project already depends on them; treat them as best-effort and expect the occasional
outage), and mfapi.in is unofficial but based on public AMFI data. Neither should be
redistributed to third parties.

### 3.5 Legal and terms-of-service constraints

| Path | Constraint |
| --- | --- |
| Kite Connect | Official; personal use; free Personal plan covers holdings/positions. Do not automate the browser login or share credentials. The data is for your own household, not redistribution |
| Upstox | Official; API usage policy and personal use; static IP registration for account APIs with the Analytics Token; one Analytics Token per account at a time; read-only, cannot place orders; do not redistribute |
| Angel One / Dhan / Groww / Breeze | Official APIs under each broker's terms; order APIs have SEBI static-IP/algo obligations; read-only portfolio use is the low-risk subset; storing trading PINs/TOTP seeds is a security decision, not just a technical one |
| Screen-scraping Groww / ICICI Direct / Zerodha web | **Not acceptable**: breaches broker terms, relies on credentials/2FA, and may amount to unauthorised access under the IT Act. Do not build it |
| Yahoo Finance | Unofficial public endpoints, no SLA, quota-limited; fine for personal use at own risk; not licensed for redistribution |
| mfapi.in | Free third-party API over AMFI data; unofficial; replaceable by direct AMFI ingestion |
| AMFI NAVAll.txt | Official, free, public; the canonical mutual-fund NAV source |
| CAS / broker statements | The owner's own data; importing it is fine. Do not share mailbox credentials or redistribute statements |
| Account Aggregator (AA) / paid aggregator | The RBI AA framework is licensed infrastructure: to consume it the deployment would have to be onboarded as a Financial Information User with a licensed AA, with entity/KYC/security/compliance obligations. A self-hosted individual cannot do this. It is also unnecessary for a single household. **Not viable** |
| NSE/BSE real-time or licensed data | Displaying end-of-day values for one's own household is one thing; redistributing or offering real-time exchange data needs an exchange data licence. The app does neither |

---

## 4. Recommendation

### Primary: (a) + (d) — keep Zerodha, make the monthly login a one-click routine

**Recommended for this owner.** The portfolio is already at Zerodha, the integration is
already written and verified in production, the price layer is free and automatic, and the
only recurring human step is one login per month (about 12 minutes a year). Adding a
reminder, a "last refreshed" date and a "Refresh now" button removes the "did it work?"
anxiety and turns an implicit monthly chore into an explicit one-click routine.

Why not the alternatives as primary:

- **(b) Upstox** is the only genuinely zero-touch official option, but it means a new broker
  account (or transferring holdings), a static IP, and a second provider integration. Keep
  it as the deliberate upgrade if zero manual steps ever becomes a hard requirement.
- **(c) statements** are the right fallback and the right path for a non-Zerodha broker, but
  as a primary they would be manual and fragile (CAS half-yearly, password protected, no
  equity ISIN index).
- **(b) Angel One / Dhan TOTP automation** works technically but stores trading credentials
  on the server. Not worth it for a monthly refresh.

### Fallback: (c0/c1) + (d) — statement / CSV into a manual account

If the owner skips the monthly login, or later moves to another broker, keep an Investment
account that is not linked to Kite and import trades or a holdings report (Zerodha Console
CSV today; a small <code>HoldingsImport</code> if a holdings-only file is all they have).
Prices continue to refresh automatically, so the portfolio remains valued. If this fallback
becomes the normal path, disconnect Kite rather than mixing a stale provider snapshot with
manual trades (see section 2.3).

### Optional upgrade: (b) Upstox Analytics Token

Only if the owner says "I never want to click anything". One 1-year read-only token plus a
static IP, a new Upstox provider, and a yearly token rotation reminder. Do not make this
the default without the owner explicitly choosing Upstox as their broker.

### Summary table

| Path | Manual effort | Automatic? | Code effort | Risk | Verdict |
| --- | --- | --- | --- | --- | --- |
| (a) Kite monthly resync + (d) prices | 1 login/month (plus setup) | All but the login | **Small** (~1–2 days) | Low | **Primary** |
| (c) Statement/CSV fallback + (d) prices | Monthly download/upload | No | None for c0; small for c1; medium/large for c2/c3 | Low–medium | **Fallback** |
| (b) Upstox Analytics Token | ~1/year, plus static IP | **Yes** | Large (~1–2 weeks) | Medium | Optional upgrade |
| (b) Angel One / Dhan TOTP | None, but stores PIN+TOTP | Yes | Large | **High** (credential risk) | Not recommended |
| (b) Groww / ICICI Breeze | Daily approval/login | No | Large | Low | No benefit over Kite |
| Scraping web portals | None | Appears to | Large | **Unacceptable** | Never |
| Paid AA/aggregator | Licensing/compliance | Yes | Out of scope | Legal | Not viable |

---

## 5. Implementation plan

Estimates assume one engineer who knows the codebase. Small is roughly 1–2 days including
tests; large is roughly 1–2 weeks.

### Phase 0 — one-time configuration (no code; owner or operator)

1. **Family settings** — Settings → Preferences: country = India, currency = INR. This
   improves Indian security search ranking and removes needless FX conversion.
2. **Price providers** — in the environment (or **Settings → Self-hosting** if the env does
   not override it) set the plural form so both price sources are enabled:
   <code>SECURITIES_PROVIDERS=yahoo_finance,mfapi</code>. Keep
   <code>EXCHANGE_RATE_PROVIDER=frankfurter</code> for FX (or set <code>yahoo_finance</code>;
   verify INR rates appear).
3. **Zerodha Kite app** — create a Kite Connect app on the personal/free plan, register
   <code>https://&lt;your-host&gt;/kite/callback</code> as the redirect URL, put
   <code>KITE_API_KEY</code> and <code>KITE_API_SECRET</code> in the environment, restart
   the web and worker services.
4. **Connect Zerodha once** — Settings → Providers → Zerodha → Log in to Zerodha; verify
   both Investment accounts appear with holdings.
5. **One-time purchase dates** — download Zerodha Console → Reports → Tradebook as CSV and
   upload it on the financial-planning **tax readiness** card. Do this after the Kite sync
   so securities already exist.
6. **Monthly calendar reminder** until Phase 1 ships (then the app emails you).

### Phase 1 — monthly resync workflow (the recommended code change)

Goal: the app tells the owner when the Zerodha holdings are stale, shows the last refresh
date, and makes the monthly login a single obvious action. No change to how holdings are
stored.

**Files to add**

| File | Purpose |
| --- | --- |
| <code>app/jobs/kite/monthly_resync_reminder_job.rb</code> | Weekly job: for every active <code>KiteItem</code> whose holdings are older than 30 days, email the family admins once and record a <code>DebugLogEntry</code> for support |
| <code>app/mailers/kite_resync_mailer.rb</code> | <code>resync_reminder(kite_item:)</code> mailer; recipients are the family's admin/super-admin users; plain-language body with the last-refresh date and a link to Settings → Providers |
| <code>app/views/kite_resync_mailer/resync_reminder.html.erb</code> and <code>resync_reminder.text.erb</code> | Follow <code>app/views/pdf_import_mailer/*</code> as the template |
| <code>config/locales/views/kite_resync_mailer/en.yml</code> | Mailer copy (other locales later) |
| <code>test/jobs/kite/monthly_resync_reminder_job_test.rb</code> | Sends when stale; does not send when fresh; does not send for unlinked/deleting items |
| <code>test/mailers/kite_resync_mailer_test.rb</code> | Recipients and subject/body rendering |
| <code>test/fixtures/kite_items.yml</code>, <code>test/fixtures/kite_accounts.yml</code> | No Kite fixtures exist today; the reminder path needs them (uuid + family fixtures) |

**Files to change**

| File | Change |
| --- | --- |
| <code>app/models/kite_item.rb</code> | Add <code>HOLDINGS_STALE_AFTER = 30.days</code>, <code>holdings_stale?</code>, <code>days_since_holdings_sync</code> and a <code>stale</code> scope. <code>last_synced_at</code> and <code>last_mf_synced_at</code> already exist and <code>record_sync!</code> already writes them |
| <code>config/schedule.yml</code> | Add a static entry (the reminder does not depend on user data, so it belongs here like the other static jobs): <code>kite_resync_reminder</code> with cron <code>0 4 * * 1</code> (Monday 04:00 UTC, about 09:30 IST), class <code>Kite::MonthlyResyncReminderJob</code>, <code>active_job: true</code>, queue <code>integrations</code> |
| <code>app/controllers/settings/kite_connections_controller.rb</code> | Add <code>sync</code>: if <code>@item.token_valid?</code> enqueue <code>Kite::SyncPortfolioJob.perform_later(@item.id)</code> and flash "refreshing"; otherwise redirect to the login action with "session expired — log in once" |
| <code>config/routes.rb</code> | Inside the existing <code>resource :kite_connection</code> block add <code>post :sync</code> |
| <code>app/views/settings/providers/_kite_panel.html.erb</code> | Show "Last refreshed: N days ago" from <code>last_synced_at</code>; a warning when <code>holdings_stale?</code>; a "Refresh now" button (new sync action) next to "Log in"; correct the hint from "reconnect once per trading day" to the agreed monthly cadence |
| <code>config/locales/views/settings/providers/kite/en.yml</code> and <code>config/locales/views/settings/kite_connections/en.yml</code> | New/updated copy; reword <code>daily_hint</code> / <code>daily_login_hint</code> so the UI stops implying a daily obligation |
| <code>test/models/kite_item_test.rb</code> | Cover <code>holdings_stale?</code>, <code>days_since_holdings_sync</code> and the <code>stale</code> scope |
| <code>test/controllers/settings/kite_connections_controller_test.rb</code> | New file: sync enqueues when the token is valid; redirects to login when expired; authorization stays admin-only |

**Optional in-app counterpart** (if the owner prefers a notification to email): add
<code>kite_resync_due</code> to <code>Insight::TYPES</code>
([insight.rb](../../app/models/insight.rb)), add a generator in
<code>app/models/insight/generators/</code>, register it in
[generator_registry.rb](../../app/models/insight/generator_registry.rb), and add locale
copy. This is preview-feature-gated, so email is the simpler default.

**Acceptance criteria**

- A Kite item with no sync for 30+ days makes exactly one email per weekly run, with the
  last-refresh date, and writes a support-visible <code>DebugLogEntry</code>.
- A Kite item synced within 30 days sends nothing.
- The provider panel shows the last refresh time and a warning when stale.
- "Refresh now" with a live token enqueues the existing sync; with an expired token it
  sends the owner to the login action.
- <code>bin/rails test test/models/kite_item_test.rb test/jobs/kite test/controllers/settings/kite_connections_controller_test.rb</code>
  is green; full suite, RuboCop, ERB lint and Brakeman clean per the pre-PR checklist.

**Why not a monthly cron that calls the Kite API?** Because after 6 AM IST the token is
dead; the job would fail every day. The trigger has to be the human login. The reminder is
what makes the monthly cadence reliable.

### Phase 2 — price-refresh hardening (keep the portfolio valued)

Small, independent of Phase 1; can ship first.

| Task | Files |
| --- | --- |
| Fix the example env so MFAPI is enabled alongside Yahoo | <code>.env.example</code> (change the singular <code>SECURITIES_PROVIDER=yahoo_finance</code> to <code>SECURITIES_PROVIDERS=yahoo_finance,mfapi</code>, or add the plural form and a comment); update deployment docs too |
| Add an official AMFI NAV ingestion path | Option A (smaller): <code>app/models/amfi_nav_importer.rb</code> plus <code>app/jobs/import_amfi_nav_job.rb</code> that parse AMFI's <code>NAVAll.txt</code> (reuse [AmfiSchemeIndex](../../app/models/amfi_scheme_index.rb)'s redirect-following and row parsing) and upsert <code>Security::Price</code> rows for IN mutual-fund securities; add it to <code>config/schedule.yml</code> after the evening market-data job. Option B (larger): a full <code>Provider::AmfiNav</code> securities provider registered in [registry.rb](../../app/models/provider/registry.rb), [setting.rb](../../app/models/setting.rb), the settings UI and locales. Option A is recommended first |
| Monthly full repair pass | <code>app/jobs/market_data_monthly_refresh_job.rb</code> (or a <code>config/schedule.yml</code> entry for <code>ImportMarketDataJob</code> with <code>args: [{ mode: "full", clear_cache: true }]</code>) on the 1st of the month, spaced so Yahoo's quota is respected |
| Health visibility | Reuse <code>DebugLogEntry.capture</code> on NAV/price failures; surface provider health in Settings → Self-hosting (Yahoo and MFAPI health widgets already exist in [hostings_controller.rb](../../app/controllers/settings/hostings_controller.rb)) |
| Tests | <code>test/models/amfi_nav_importer_test.rb</code> (or a provider test with a VCR fixture / <code>test/fixtures/files/NAVAll.txt</code>), <code>test/jobs/import_amfi_nav_job_test.rb</code> |

**Acceptance criteria:** with only Yahoo + MFAPI enabled, a Zerodha equity holding and a
Coin fund each have prices for the last trading day after the evening job; a fund keeps
pricing even if mfapi.in is down once the AMFI importer exists; the demo no longer silently
skips pricing because providers are unconfigured.

**Do not** throttle the daily job to monthly. Daily closes are free, improve charts and
XIRR, and are what makes the portfolio believable between logins.

### Phase 3 — fallback statement / CSV path (only if needed)

**3a. No new code (document this):** manual Investment account plus trades CSV import
(<code>date,ticker,qty,price,currency,name</code>), or the existing Console tradebook
importer for Zerodha purchase dates. Prices refresh automatically. This is sufficient for a
non-Zerodha broker whose trade history can be exported.

**3b. Holdings CSV import (small, recommended if 3a is not enough):**

| File | Purpose |
| --- | --- |
| <code>app/models/holdings_import.rb</code> | New <code>Import</code> subclass: columns <code>date, isin, ticker, exchange_operating_mic, currency, qty, price, name</code>; resolves securities (ISIN first via a small lookup, then ticker via [Security::Resolver](../../app/models/security/resolver.rb)); writes holdings snapshots into a **manual** account; dry-run and idempotency like <code>TradeImport</code> |
| <code>app/models/import.rb</code> | Add <code>HoldingsImport</code> to <code>TYPES</code> |
| <code>app/controllers/imports_controller.rb</code>, uploads/configurations/views | Route the new type through the existing CSV upload and mapping UI; XLSX must be saved as CSV (the structured pipeline is CSV-first) or a separate XLSX reader has to be added |
| <code>app/views/import/configurations/_holdings_import.html.erb</code> | Mapping UI, following <code>_trade_import.html.erb</code> |
| locales + tests | <code>config/locales/views/imports/…</code>, model tests with fixtures, an import integration test |

Caveat: import into a **manual** account. Importing a snapshot into a Kite-linked account
would fight the provider snapshot/reverse-calculator model (section 2.3).

**3c. PDF / CAS import (medium–large, only on explicit request):**

1. Add <code>InvestmentStatementImport &lt; PdfImport</code> (or extend
   <code>PdfImport</code>'s <code>statement_with_transactions?</code> and row generation)
   and add the type to <code>Import::TYPES</code>.
2. Extend the LLM extraction schemas/prompts in
   [provider/anthropic/pdf_processor.rb](../../app/models/provider/anthropic/pdf_processor.rb)
   and [provider/openai/pdf_processor.rb](../../app/models/provider/openai/pdf_processor.rb)
   with a holdings/trades schema (ISIN, symbol, exchange, qty, average cost, price, date).
3. Add password-protected PDF support (a <code>pdf_password</code> field plus decryption
   before the provider call, or document "remove the password and upload" as the first step
   — CAS PDFs are commonly locked with the PAN).
4. Add an equity ISIN-to-symbol index (NSE/BSE security master, or the broker's own
   symbol+ISIN columns). MF ISIN to AMFI scheme code already exists; equities do not.
5. Do not extend [BankAlert::ImapClient](../../app/models/bank_alert/imap_client.rb) to fetch
   PDF attachments: automatic statement ingestion was removed on 2027-01-02
   (`PROJECT_DETAILS.md` §51). Use manual statement uploads if needed.

### Phase 4 — optional Upstox provider (true zero-touch; only if the owner chooses it)

Model it on Kite; it is a normal second investment provider.

| Area | Files |
| --- | --- |
| Migration | <code>db/migrate/&lt;timestamp&gt;_create_upstox_items_and_accounts.rb</code> — <code>upstox_items</code> (family unique, encrypted <code>access_token</code>, <code>token_expires_at</code>, <code>status</code>, <code>last_synced_at</code>, <code>last_error</code>, <code>scheduled_for_deletion</code>) and <code>upstox_accounts</code> (item, segment equity/mutual_fund, currency INR, <code>last_holdings_sync</code>, raw payload) |
| Models | <code>app/models/upstox_item.rb</code> (plus <code>provided.rb</code>, <code>importer.rb</code>, <code>unlinking.rb</code>), <code>app/models/upstox_account.rb</code> (<code>ensure_account_provider!</code>) |
| Provider client | <code>app/models/provider/upstox/client.rb</code> — bearer token, <code>GET /v2/portfolio/long-term-holdings</code> (and the Mutual Fund holdings endpoint), rate limiting/backoff, error normalisation, <code>DebugLogEntry</code> on failures |
| Sync | <code>app/models/provider/upstox/holdings_sync.rb</code> — map <code>isin</code>, <code>trading_symbol</code>, <code>exchange</code>, <code>quantity</code>, <code>average_price</code>, <code>last_price</code> to <code>Security</code>/<code>Holding</code> exactly like [Kite::HoldingsSync](../../app/models/provider/kite/holdings_sync.rb); MIC <code>NSE → XNSE</code>, <code>BSE → XBOM</code>; <code>price_provider "yahoo_finance"</code>; optionally a mutual-fund sync |
| Adapter | <code>app/models/provider/upstox_adapter.rb</code> (<code>Provider::Factory.register("UpstoxAccount", self)</code>, <code>supported_account_types = %w[Investment]</code>, institution metadata upstox.com) |
| Family + settings | <code>app/models/family/upstox_connectable.rb</code> (plus include in [family.rb](../../app/models/family.rb)), <code>app/controllers/settings/upstox_connections_controller.rb</code>, <code>app/views/settings/providers/_upstox_panel.html.erb</code>, entries in [settings/providers_controller.rb](../../app/controllers/settings/providers_controller.rb) and [provider/metadata.rb](../../app/models/provider/metadata.rb), route in <code>config/routes.rb</code>, locales in <code>config/locales/views/settings/providers/upstox/</code> and <code>…/upstox_connections/</code> |
| Scheduling | <code>app/services/upstox/sync_scheduler.rb</code> upserting a monthly cron (for example <code>0 4 1 * *</code> Asia/Kolkata, first of the month) via <code>config/initializers/sidekiq.rb</code>; a 30-days-before-expiry warning job for the 1-year token; <code>app/jobs/upstox/sync_portfolio_job.rb</code> |
| Tests | <code>test/models/upstox_item_test.rb</code>, <code>test/models/provider/upstox/holdings_sync_test.rb</code> (VCR fixture of the holdings response), <code>test/models/provider/upstox_adapter_test.rb</code>, panel/controller test, job/scheduler tests |

**Deployment prerequisite:** whitelist the server's static IP in Upstox's Developer Apps
console, and store the Analytics Token encrypted. The token is read-only and valid for a
year; rotate it annually (the expiry job should email 30 days before).

**Trade history / tax:** Upstox exposes order/trade/P&amp;L endpoints, but the exact
purchase-date coverage should be verified against the Console-tradebook-style need; do not
assume it replaces the one-time tradebook import until tested.

### Rollout and verification

1. Ship Phase 2 first (config + AMFI importer): it makes existing portfolios honest without
   changing their ingestion path.
2. Ship Phase 1 (reminder + refresh button): verify in production by setting a test item's
   <code>last_synced_at</code> 31 days back in a console, running the job, and checking the
   email and the panel.
3. Run <code>bin/rails test</code> plus the targeted tests; <code>bin/rubocop</code>;
   <code>bundle exec erb_lint</code>; <code>bin/brakeman</code>;
   <code>bin/rails zeitwerk:check</code> in production mode.
4. Operational checks: <code>/settings/debug</code> for <code>market_data</code>,
   <code>security_price_fetch</code> and <code>provider_sync</code> categories; Sidekiq Web
   for the <code>integrations</code> and <code>scheduled</code> queues; verify price rows
   exist for one NSE equity and one AMFI fund.
5. Do not add migrations to <code>kite_items</code> in Phase 1 unless the optional
   <code>last_resync_reminder_at</code> audit column is wanted; the weekly job does not need
   it.

---

## 6. One-time manual steps for the owner

These are the only things a non-programmer has to do. Steps 1–4 are one-time; step 5 is the
monthly routine.

1. **Tell the app you are in India.** Settings → Preferences → country = India, currency =
   INR.
2. **Turn on both price sources.** Settings → Self-hosting → enable **Yahoo Finance** and
   **MFAPI.in** (Yahoo for shares, MFAPI for mutual funds). If your server is configured
   with environment variables, ask the operator to set
   <code>SECURITIES_PROVIDERS=yahoo_finance,mfapi</code> instead — environment variables win
   over the checkboxes.
3. **Create your free Zerodha API app.** On Zerodha's developer site create a **Personal**
   Kite Connect app (free for viewing holdings/positions), set its redirect URL to
   <code>https://&lt;your Sure address&gt;/kite/callback</code>, and give the two
   credentials (<code>KITE_API_KEY</code>, <code>KITE_API_SECRET</code>) to the person who
   operates the server to put in the environment file. Restart the app.
4. **Connect Zerodha once.** Settings → Providers → Zerodha → Log in to Zerodha. You should
   see two new accounts: **Zerodha Equity** and **Zerodha Coin (Mutual Funds)**, with your
   holdings and a portfolio value. Then, once, upload your Zerodha Console → Reports →
   Tradebook CSV on the financial-planning **tax readiness** card, so the app knows when
   each share was bought.
5. **Monthly routine (about one minute).** On the 1st (a reminder will email you once Phase
   1 ships): Settings → Providers → Zerodha → **Log in to Zerodha** → return to the panel
   and click **Refresh now** (the login already triggers a sync; the button is for
   reassurance). Check that "Last refreshed" says today. Prices, balances and charts update
   automatically every weekday and do not need this login.

**How to tell something is wrong**

- The Zerodha panel says "session expired": normal, just log in again — that is the monthly
  step.
- Holdings show but values/charts stopped changing: check **Yahoo Finance** and
  **MFAPI.in** are still enabled in Settings → Self-hosting, then look at
  <code>/settings/debug</code> for <code>market_data</code> /
  <code>security_price_fetch</code> errors.
- A new purchase does not appear: the Kite session was expired that day; log in once and it
  will import (and the daily trade capture only sees trades while a session is live — the
  Console tradebook re-import covers the gap).
- Tax figures look thin: the Console tradebook import has not been run, or a symbol was
  unknown; run it again after the next Kite sync (it is safe to run twice).

---

## 7. Verification, sources and caveats

### Code paths verified for this document

| Area | Files |
| --- | --- |
| Kite models and credentials | <code>app/models/kite_item.rb</code>, <code>app/models/kite_account.rb</code>, <code>app/models/kite_item/{importer,provided,unlinking}.rb</code>, <code>app/models/family/kite_connectable.rb</code> |
| Kite provider | <code>app/models/provider/kite/{authenticator,client,holdings_sync,mutual_fund_sync,balance_sync,trade_importer}.rb</code>, <code>app/models/provider/kite_adapter.rb</code> |
| Kite scheduling and UI | <code>app/services/kite/sync_scheduler.rb</code>, <code>app/jobs/kite/{sync_portfolio,check_token_expiry}_job.rb</code>, <code>config/initializers/sidekiq.rb</code>, <code>config/sidekiq.yml</code>, <code>app/views/settings/providers/_kite_panel.html.erb</code>, <code>app/controllers/settings/kite_connections_controller.rb</code>, <code>app/controllers/kite/callbacks_controller.rb</code> |
| Securities and prices | <code>app/models/security.rb</code>, <code>app/models/security/{provided,resolver}.rb</code>, <code>app/models/security/price/importer.rb</code>, <code>app/models/security/price/import_windows.rb</code>, <code>app/models/provider/{yahoo_finance,mfapi}.rb</code>, <code>app/models/amfi_scheme_index.rb</code> |
| Market data schedule | <code>app/services/{market_data_scheduler,cron_scheduler,auto_sync_scheduler}.rb</code>, <code>app/jobs/{import_market_data,market_data_history_backfill,security_health_check}_job.rb</code>, <code>app/models/{market_data_importer,account/market_data_importer}.rb</code>, <code>config/schedule.yml</code> |
| Holdings and accounts | <code>app/models/holding.rb</code>, <code>app/models/holding/{materializer,forward_calculator,reverse_calculator}.rb</code>, <code>app/models/balance/materializer.rb</code>, <code>app/models/account/syncer.rb</code>, <code>app/models/family/syncer.rb</code>, <code>app/models/account.rb</code> (<code>current_holdings</code>, <code>manual?</code>) |
| Imports | <code>app/models/import.rb</code>, <code>app/models/{trade_import,pdf_import,account_statement}.rb</code>, <code>app/models/portfolio/console_tradebook.rb</code>, <code>app/controllers/imports_controller.rb</code>, <code>app/controllers/import/uploads_controller.rb</code>, <code>app/models/provider/{anthropic,openai}/pdf_processor.rb</code> |
| Provider enablement and settings | <code>app/models/setting.rb</code> (<code>enabled_securities_providers</code>, market-data sync fields), <code>app/models/provider/registry.rb</code>, <code>app/controllers/settings/hostings_controller.rb</code>, <code>app/views/settings/hostings/_provider_selection.html.erb</code>, <code>.env.example</code> |
| Existing IMAP base (feature in tree) | <code>app/models/bank_alert_mailbox.rb</code>, <code>app/models/bank_alert/{imap_client,mailbox_sync,ingestor}.rb</code>, <code>app/jobs/bank_alert_mailbox_sync_job.rb</code>, <code>config/schedule.yml</code> (<code>sync_bank_alerts</code>) |
| Demo state | Read-only <code>bin/rails runner</code> queries (schema, settings, counts) |

### External sources checked (2026-11-28)

- Zerodha Kite Connect v3 user docs — access token expires 6 AM next day, refresh token only
  for approved platforms: <https://kite.trade/docs/connect/v3/user/>
- Zerodha Kite Connect orders docs — <code>GET /trades</code> is "all executed trades for
  the day": <https://kite.trade/docs/connect/v3/orders/>
- Zerodha support — Personal plan free for orders/positions/holdings/funds; Connect
  ₹500/month for data:
  <https://support.zerodha.com/category/trading-and-markets/general-kite/kite-api/articles/historical-data-and-live-market-data-payment-plan>
- Upstox Analytics Token (1-year read-only):
  <https://upstox.com/developer/api-documentation/analytics-token/>
- Upstox Analytics Token portfolio/static-IP announcement (effective 6 Jun 2026):
  <https://upstox.com/developer/api-documentation/announcements/analytics-token-static-ip/>
- Upstox holdings endpoint:
  <https://upstox.com/developer/api-documentation/get-holdings/>
- Upstox access-token expiry (03:30 next day):
  <https://upstox.com/developer/api-documentation/get-token/>
- Angel One SmartAPI JWT validity (24–28 h):
  <https://smartapi.angelone.in/smartapi/forum/topic/4137/changes-in-jwt-token-validity>;
  SDK token renewal: <https://github.com/angel-one/smartapi-python>
- DhanHQ authentication (24-hour tokens, API key/secret valid 12 months, TOTP, static IP):
  <https://docs.dhanhq.co/api/v2/authentication>; holdings:
  <https://docs.dhanhq.co/api/v2/portfolio/get-holdings>; renew token:
  <https://docs.dhanhq.co/api/v2/authentication/renew-token>
- Groww Trading API authentication (daily 6 AM token; daily approval flows):
  <https://groww.in/trade-api/docs/curl>
- ICICI Direct Breeze (official, free):
  <https://www.icicidirect.com/futures-and-options/api/breeze>
- SEBI revised CAS timelines (monthly if transaction, otherwise half-yearly): secondary
  summary at
  <https://mehta-mehta.in/sebi-update-revised-timelines-for-issuance-of-consolidated-account-statement-cas-by-depositories/>
  — re-check the SEBI circular before relying on the cadence.
- NSDL CAS covers demat plus MF: <https://nsdlcas.nsdl.com/ecas/ecas.php>; CDSL CAS FAQ:
  <https://www.cdslindia.com/cas/FAQ.html>
- AMFI official NAV file: <https://www.amfiindia.com/spages/NAVAll.txt>
- mfapi.in (community, unofficial): <https://www.mfapi.in/docs/>

### Caveats / things to re-check at implementation time

- **External terms, prices and token lifetimes change.** The facts above were read from the
  official docs on 2026-11-28; re-open the pages before shipping a new provider.
- **Yahoo Finance is not an official licensed API.** The app already relies on it; keep it
  best-effort, never as an SLA, and never redistribute its data.
- **mfapi.in is unofficial.** Its data comes from AMFI, but the service is a single
  third-party dependency; the Phase 2 AMFI importer is the resilience fix.
- **CAS cadence** (monthly vs half-yearly) comes from a secondary summary of the SEBI
  circular; verify the circular if CAS import is prioritised.
- **The Upstox Mutual Fund holdings endpoint** was confirmed to exist in Upstox's docs but
  its exact path was not fetched; check it when implementing.
- **Upstox static IP:** a home broadband IP is usually dynamic. Confirm with the ISP or run
  the deployment behind a static-IP VPS before promising zero-touch.
- **UI wording:** no UI was changed for this research; if the owner is quoted "reconnect
  daily" anywhere, Phase 1 replaces that copy.
- **Anything requiring a paid aggregator licence** (RBI Account Aggregator / FIU onboarding)
  is out of scope for a self-hosted individual and is not recommended.
