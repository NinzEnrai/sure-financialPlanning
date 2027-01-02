# Handoff — Sure Financial Planning

Last updated: 2027-01-02 (Asia/Kolkata)

## Where things stand

- Production checkout/repository: `/root/Sure-FinancialPlanning`, branch
  `main` includes the upstream merge, is pushed to `origin/main`, and was
  deployed to CT105 on 2027-01-02 from `72ffa40c5` (see `git log` for this
  handoff follow-up commit). Live app: Ruby **3.4.13**, Puma **7.2.5**,
  Sidekiq **8.0.5**, **589 migrations**, **190 tables**, services active,
  sign-in page 200, encryption backfill completed (version 14).
- Upstream merge is on local `main`, `origin/main` and
  `sync/upstream-20270102` (checked out at
  `/root/Sure-FinancialPlanning-upstream-sync`). It merges
  `upstream/main` at `29289e0b7` (2 Jan 2027) into `main`: **1,509
  commits, 5,122 files, 91 new migrations, 103 conflicts resolved**, merge
  commit `fba9cb20d`.
- Old `main` backup: local branch
  `backup/main-before-upstream-sync-20270102`.
- Final full Rails suite on the merged code: **27,446 runs, 293,422
  assertions, 0 failures, 0 errors, 34 skips** on a fresh test database at the
  final commit.
- Browser tests on the merged code: three targeted batches (143, 46 and 74
  runs) with all failures fixed and the affected files rerun green (final
  reruns: 18 runs/191 assertions, 13 runs/137 assertions and 25 runs/241
  assertions; see `PROJECT_DETAILS.md` §54.5).
- RuboCop: **4,414 files inspected, no offenses**. Brakeman: **0 security
  warnings**. ERB lint on `app/views` and `app/components`: clean. Zeitwerk
  check: exit 0.
- See `PROJECT_DETAILS.md` §54 for the merge record, migration rename and
  deployment prerequisites.
- **Do not run the unit suite and the system suite concurrently** in this environment: six
  unit workers plus Chromium produce false failures (timing/DB pressure). Run them one after
  the other.

## Upstream merge deployed (2027-01-02)

- Worktree: `/root/Sure-FinancialPlanning-upstream-sync`; branch:
  `sync/upstream-20270102`; merge commit: `fba9cb20d`; integration fixes:
  `c8c5f2d20`.
- Deployed to CT105 on 2027-01-02 from `72ffa40c5`; `origin/main` contains the
  merged code (this handoff commit is the only later one). Deployment steps:
  - Installed Ruby **3.4.13** under `/root/.rbenv/versions/3.4.13` (copied the
    prebuilt `/opt/ruby-3.4.13`) and installed the merged gems; libvips was
    already present.
  - Backed up the production database and storage, rebuilt Tailwind/assets,
    ran `db:migrate` (**589 migrations**, **190 tables**), and restarted
    `sure` and `sure-worker`.
  - Ran the documented encryption backfill: dry run and write both clean
    (`failed_count: 0`, 9 rows updated; completion flag version 14).
- Validation at merge time: a fresh database and a restored copy of the local
  production dump both ran all **589 migrations** and ended with **190 tables**.
  The real production database was migrated during the deployment on
  2027-01-02.
- Verified after restart: both services active; `/` redirects to
  `/sessions/new` (200); Tailwind CSS returns 200; Puma/Sidekiq run Ruby
  3.4.13. `bin/deploy`'s built-in smoke curl can race Puma startup on this
  host and print HTTP 000; check manually before treating deploy as failed.
- Backups retained on CT110 (mode 600):
  `/root/sure_prod_before_upstream_20270102.dump`,
  `/root/sure_storage_before_upstream_20270102.tar.gz` and
  `/root/sure_prod_before_backfill_20270102.dump`.
- Preserved fork features: bank alerts (including Ignore all), offline AU
  statement parser and manual PDF import, tax and financial-planning/FIRE
  pages, Kite/Zerodha, API permission fixes, lazy dashboards/reports and mobile
  UX. Details and integration fixes are in `PROJECT_DETAILS.md` §54.2–54.4.

## Latest work (2026-12-30)

### Mobile/ADHD dashboard roadmap and performance

- Added the dashboard **Needs attention / All clear** card and bank-email automation health.
- Added mobile navigation/44px targets/PWA shortcuts/quick-add and mobile regression coverage.
- Lazy-loaded the mobile account sidebar and mobile dashboard chart cards; mobile user agents
  skip the CSS-hidden desktop sidebar.
- Measured mobile dashboard server time: **~367 ms → ~173 ms** (about **53% faster**).
- Heavy dashboard cards now lazy-load on **desktop too**, and their data is deferred; a
  25-request warm-process benchmark measured **174.5 ms → 87.0 ms** median (~50% faster),
  p90 203.2 → 114.9 ms, queries 72 → 50.
- These are dashboard results, not a global app-wide claim.
- Performance context, LOC counts and reduction opportunities: `docs/codebase-review.md`.
- Roadmap: `docs/comprehensive-dashboard-roadmap.md`.

### AU Bank email alerts

- Verified sender: `cbsalerts@au.bank.in`.
- Example: `Your AU A/C X2996 has been debited by INR 113.00 on 29-DEC-2026
  towards UPI/DR/672997956675/MR KISHAN SINGH/N. Available Balance: INR 2,269.43`.
- `BankAlert::Parser` now recognizes the sender and parses UPI/DR references and
  merchants (including trailing bank/suffix segments). Fixtures 31–33.
- AU-specific email parser: `app/models/bank_alert/parser.rb`.
- Mailbox sync skips any message with a PDF attachment; use an alerts-only
  Gmail label. Automatic monthly statement ingestion is gone.
- The imported transaction name is now the full bank narration (for example
  `UPI/DR/.../Blinkit/HDFC/50200` or `NEFT CR-... -ZERODHA`), so contains
  rules can match it. The short payee is unchanged in the alert list.
- **Needs attention** has an **Ignore all** action for unmatched/failed alerts;
  imported alerts and transactions are untouched.

### AU statement PDF import and duplicates

- **Manual only since 2027-01-02.** Automatic PDF attachment ingestion from the
  mailbox was removed; the **Parse a statement offline** box and this parser
  remain for manual uploads. See `PROJECT_DETAILS.md` §51.
- The AU statement format lives in `app/models/bank_statement/formats.rb`
  (`AuSmallFinance`); the generic PDF/table pipeline is
  `BankStatement::OfflineParser`, `BankStatement::TableParser`,
  `Pdf::TextExtractor` and `Pdf::TextTable`.
- `PdfImport#process_offline` parses supported statements without AI and can
  auto-assign a mapped AU account, generate/publish rows, and reuse the existing
  reconciliation checks.
- Added the **Parse a statement offline** box above **Bank accounts** in
  Settings → Bank emails.
- Real 5-page AU statement verified: **88 transactions**, debit total
  **₹43,224.76**, credit total **₹13,970.00**, matching the statement.
- Duplicate behavior verified:
  - same PDF re-upload returns the existing statement/import and adds nothing;
  - an existing transaction is matched by account + amount + currency + date within
    3 days, marked reconciled and skipped; one pre-existing ₹113 entry reduced the
    real import from 88 to **87 new rows**.
- Account mapping is required for automatic assignment/import; add it once in
  Settings → Bank emails → Bank accounts. Otherwise choose the account on the
  review screen once and the app remembers it.
- Statement transaction names are still raw UPI narration; amounts, dates,
  references and balances are parsed correctly.

### Optimization and bug-fix pass (same day)

- **Permission fix:** auto-assignment filters mappings to accounts writable by the
  uploading user; auto-publish also checks `accounts_writable_by?`. A read-only
  shared member cannot auto-assign or publish through someone else's mapping.
- **DocumentImport isolation:** offline AU parsing and auto-publish run only for the
  dedicated `PdfImport` option; `DocumentImport` PDFs stay on the AI/document path.
- **Reference preservation:** offline statement rows now copy the parsed UTR/cheque
  reference into notes, matching the AI extractor.
- **Oversized statement:** auto-publish rescues `Import::MaxRowCountExceededError`
  and redirects with an error instead of a 500.
- **Year-end date test:** test expectation now uses the year-aware short format
  matching `BillsHelper#bills_upcoming_date`.
 - **Sidebar cache key:** reuses request-memoized `Current.account_share_version`
   instead of repeating the AccountShare COUNT/MAX query.

### Second parallel pass (same day)

- **Transactions:** Upcoming tab lazy-loads through the upcoming endpoint
  and the filter popover loads on demand (page average 399.5 -> 274.8 ms).
- **Bills:** recurrence rules/accounts eager-loaded (overview 85 -> 56 queries,
  all-bills 71 -> 41, settings 14 -> 9).
- **Sidebar:** account-group bodies rendered once and reused (32.5 -> 26.2 ms;
  group partials 20.5 -> 11.3 ms).
- **Reports:** net-worth, multi-month trends, and preview spending deferred
  into Turbo frames; frame preview gating and full-page category links fixed.
- **Dashboard:** outflows-donut data and balance-sheet classification groups no
  longer built on first response (warm 161 -> 96 ms; cold 489 -> 345 ms).
- **Statement parser:** single signed Amount column plus separate Dr/Cr column
  supported; zero-row tables logged.
- **AU mapping fix:** read-only exact last-4 no longer falls through to a
  writable last-3 mapping.
- **Upcoming gate:** endpoint returns 404 when recurring transactions are off.

### Follow-up fixes and test-suite trim (2026-12-31)

- **Dashboard:** lazy sections with no data remove their card instead of
  showing a 404 `Content missing`; the section endpoint rejects non-lazy keys.
- **Sidebar:** the lazy mobile sidebar receives the active account id, so
  highlight, expanded group and fragment cache key match the page it came from.
- **Transactions:** active filters are serialized into the search form until
  the lazy filter popover loads, then removed to avoid duplicates; Clear
  filters now leaves the Turbo frame.
- **Reports:** frame requests enforce the index's empty/inaccessible visibility
  rules; multi-month and print tests use a six-month period so they pass in January.
- **Test cleanup:** removed **1,333 lines** of test code (262,626 -> 261,293)
  with identical test and assertion counts in every refactored scope:
  - provider panel tests: 6 shared request/assertion helpers, 75 calls; 27
    provider controller files 11,151 -> 10,809 (-342), net -286 including helper;
  - table-driven cases: OAuth registration, Valuation::Name, QIF dates,
    financial-planning card renders, Binance ticker parsing, Enable Banking
    import/balance/dedup, SimpleFIN balance mapping, CoinStats matching (-1,047).
  - Including 8 new regression tests from the bug fixes, the suite is **1,236
    lines smaller** than before this round.
- **Current size:** production source **287,629** lines, tests **263,014**
  lines, total **550,643** lines (see `docs/codebase-review.md`).

### Extended bug audit (2026-12-31)

- **API permissions:** trades, valuations, transaction updates/deletes and
  imports now enforce account-share/write permissions; foreign category,
  merchant and tag ids are rejected; invite claims are locked and atomic;
  import preflight is user-scoped.
- **Imports and statements:** fixed the Dr/Cr parser column collision, old
  SureImport re-publish guard, emailed statement status/mapping refresh,
  mapping type validation, assistant import scoping and API import mapping
  sync.
- **Bank alerts and sync:** cross-channel dedup uses the parsed bank
  reference, long/grouped account masks parse, failed statement attachments
  surface, redelivered alerts no longer count as new, post-sync runs once,
  and SnapTrade failures clear `activities_fetch_pending`.
- **Planning and goals:** savings-rate monthly series matches headline
  semantics, portfolio allocation uses total portfolio value, emergency/debt
  summaries honour `include_in_finances`, private linked accounts are hidden
  across goal/planning/budget/insight surfaces, assistant goals are
  user-scoped, and goal priority/inflation plus custom budget periods work.
- **Trades/reports:** removed stale trade category paths that caused 500s;
  valid trade `category_id` now returns 422 and report category filters skip
  trades. OpenAPI docs regenerated.
- **Transactions perf:** index no longer loads projected recurring records
  just to decide the empty state; its Upcoming frame still loads them.
- **Verification:** full suite **15,078 runs, 95,467 assertions, 0 failures**;
  targeted goal/import browser tests **8 runs, 35 assertions, 0 failures**;
  full RuboCop **3,413 files, no offenses**; Brakeman 0 warnings.

### Verification gaps / next focus

- Full suite is green at the integrated tip. Re-run once more only after any new edits.
- The larger remaining performance lever is global app speed; mobile and desktop
  dashboard targets are met, but reports/transactions and other pages are not optimized.
- Full context and open items: `PROJECT_DETAILS.md` §50.

## Critical fix already landed — do not regress

Bank alerts were importing with inverted signs. In this app:

- positive entry amount = outflow/expense
- negative entry amount = inflow/income

`BankAlert#signed_amount` now returns positive for a debit and negative for a credit. Regression coverage:

- `test/models/bank_alert/ingestor_test.rb`
- `test/controllers/settings/bank_alerts_controller_test.rb`

## Fixes landed: first continuation batch (on top of `9950e0c94`)

| Commit | Fix |
| --- | --- |
| `d858aca99` | Income-statement median/average stats now apply the same account-status and investment-activity filters as `Totals`; report FX conversion uses the nearest recorded rate (previous day if any, else next later day) instead of exact-date-or-1, matching the balance-sheet series. Legacy equivalence SQL mirrors updated. |
| `edacc45c0` | IMAP sync reads *every* message in the since-window in batches instead of keeping only the newest 50 (the cursor then advanced past the skipped mail). Statement PDFs labelled `application/octet-stream` are accepted by filename. |
| `c0d69c84d` | `CapitalGainsEstimate` surfaces `unconverted_count`; `RealisedGains#empty?` no longer hides a year whose sales all lacked FX; the capital-gains card shows the warning. |
| `fb999fb10` | Annual review measures the yearly net-worth change from the first recorded balance snapshot instead of a gap-filled zero, via `BalanceSheet#net_worth_tracked_from`. |
| `7f17336be`, `3d3706b4c` | The tax profile's declared HRA exemption feeds the calculator when statutory inputs are incomplete (capped by entered HRA/rent); the statutory calculation still wins when all inputs exist; the contradictory "HRA needs Basic + DA" warning is suppressed. |
| `da62ce2bd` | New `Goal#earmark_pace` scales pace by the goal's backing share; `GoalFunding` uses it so goals sharing one account no longer each claim the whole inflow. |
| `73c8f504f` | Provider accountable writes are allow-listed per accountable type (currently CreditCard's provider-owned fields). |

## Fixes landed: second audit round (unlimited Haiku review + own audit)

| Commit | Fix |
| --- | --- |
| `e4bb7ac1e` | Added `ExchangeRate.nearest_rate_join_sql` and moved every remaining **report** query to it: investment-statement totals/period returns, portfolio money-weighted-return cash flows, and the transactions-page totals. These previously joined the exact date and converted at 1:1; they now agree with the income statement and the balance-sheet chart. |
| `8822ebd55` | Tax harvesting converts each lot's cost at **its own purchase date**, not the latest price date. The old behaviour folded the currency move into the loss and could invent a harvesting loss from a real gain. |
| `c3919b3bb` | 80D now has separate **self and parents** buckets with their own age-based caps (the config already carried the parents limits; the calculator ignored them). Adds `deductions_80d_parents` + `parents_senior` calculator inputs and parents headroom in the optimiser. |
| `4af33e087` | A failed IMAP check no longer advances `last_checked_at`; the next run retries the same window instead of stepping over unread mail. Per-message read failures are captured in `DebugLogEntry`. |
| `ce6028002` | Statement parsing takes the document's **first** "Account Number" (the statement's own, usually in the header) instead of the last match, which could be a beneficiary account and map the statement to the wrong Sure account. |
| `fa2e8847f` | Investment-flow totals report contribution reversals with the right direction (negate the signed sum instead of ABS), so a period that only reverses a contribution shows money going back out. |

## Fixes landed: third audit round (Hy4-preview reviewer, unlimited read-only)

| Commit | Fix |
| --- | --- |
| `721156c53` | **High, regression from `4af33e087`.** Per-message failures now have their own rescue inside the mailbox loop. Because a failed check no longer advances the cursor, one unreadable message used to abort the batch and re-raise on every run, freezing the window and silently stopping all later bank alerts. Blank non-statement mail is skipped (promo/image-only inbox mail is not an error). |
| `ef37a826e` | The transactions-page totals and the investment-statement totals caches now include `ExchangeRate.maximum(:updated_at)` and their version strings are bumped (`transaction_search_totals/v4`, `investments totals_query/v3`). Without this, figures converted before the nearest-rate deploy (or before a new rate landed) kept being served. |
| `007960e76` | `TaxProfile#total_declared_deductions` now includes the parents' 80D bucket (stored in `calculator_inputs`), so the planning card and the calculator agree instead of showing 25,000 beside a 75,000 deduction. |
| `518fdee3f` | `TaxReadiness` accepts `financial_year:` and the capital-gains prefill passes the profile's selected year. It previously always used the current FY, writing 2026-27 gains into a 2025-26 calculation. |
| `eabddfaa8` | `BankStatement::OfflineParser.account_last3` now takes the **first** masked account reference, matching `account_last4` (the bug fixed in `ce6028002` had only fixed last4). |

## Fixes landed: fourth audit round (Haiku reviewer; Hy4 second pass cancelled)

The user asked for two reviewers (Hy4 and Haiku) but cancelled the review before completion, so
only Haiku's completed report was actioned. Its verified findings were fixed:

| Commit | Fix |
| --- | --- |
| `a38ef3388` | Bank-alert parser no longer turns a refund/cashback **credit** that mentions the original purchase into a debit. A reward credit only keeps debit direction when the same message has a real money-out verb (debited/withdrawn/paid/spent/sent/transferred). Adds refund and cashback credit tests. |
| `a286b2d51` | 44ADA professional income now **adds** "Other business income" to the deemed 50% amount instead of replacing it (the entered amount was silently dropped whenever receipts were positive). |
| `780913bbb` | "Use recorded capital gains" now prefills only **listed-equity** 111A/112A gains. Gold, property, foreign/unlisted shares and debt funds are no longer taxed at the listed-equity rates. If only non-listed-equity gains exist it reports that instead of writing them into the equity fields; if both exist it warns that the other gains must be entered separately. |
| `148d42c31` | Tax transaction prefill converts each foreign-currency entry to the family currency at the entry date (previously, e.g., USD 500 was added as 500 rupees). Rows with no rate are skipped and logged. |
| `dd812a3c2` | CSV duplicate detection edge cases: a **nameless** row is no longer matched on amount+date alone (so a different purchase is not silently skipped), and the ±2-day window is now an exact-date-first fallback that only claims entries from a provider sync or an earlier import — not a manual entry a couple of days earlier. |
| `cdaa167b5` | `TaxReadiness` keeps the **calendar year** for non-Indian families in January-March (the April-March rule had made Jan-Feb report last year's window). |
| `4e7164fcf` | A mailbox run that skipped unreadable messages now records a **failed check** (last_error shows how many messages could not be imported) instead of looking like a clean run. A nil fetch-level message is also handled safely. |

## Feature: duplicate detection when importing CSV transactions

`e639c4409` adds it. When a CSV "Import transactions" is published, each row is compared with
entries already in the target account:

- same **account**, exact **signed amount** and **currency**, date within **±2 days** (a bank
  export's posting date can differ from a provider's), and an **equivalent name** — case,
  punctuation and repeated whitespace are ignored (`ProviderImportAdapter.normalized_import_name`);
- provider-synced entries are included in the comparison, and a row that matches one is **skipped**
  instead of creating a second copy. The provider row is left untouched (no import lock, no rewrite);
- a row that matches an entry already owned by an **earlier import** is also skipped, so uploading
  the same file twice imports nothing new;
- a row that matches a plain **manual** entry still updates that entry as before (category, tags,
  notes, import link);
- the number skipped is stored in `imports.skipped_duplicates_count` and shown on the completed
  import screen ("N duplicate transactions were already in your ledger").

Deliberately unchanged:

- identical rows **within one CSV** still all import. Two identical vending-machine purchases on
  the same day are legitimate and existing tests enshrine that behaviour; collapsing them would
  delete real transactions.
- **no automatic deletion of pre-existing duplicate ledger rows.** Removing historical entries is
  destructive and needs a product decision (a preview-and-confirm cleanup could be built later).
- statement/PDF imports already reconcile against existing entries (3-day window, provider entries
  included) and were not changed.

Deploy note: this adds one column, `imports.skipped_duplicates_count` (default 0). Run migrations.

## Remaining audit findings: status

1. **IMAP skip — FIXED** (`edacc45c0`, plus `4af33e087`, plus the per-message rescue in `721156c53`).
   Follow-up worth doing: no UID high-water mark, so a first sync or one after a long outage
   re-reads the whole window and marks fetched mail `\Seen`. A cursor column (last UID +
   UIDVALIDITY) and marking only imported messages as seen would bound the work.
2. **Missing FX silently becomes rate 1 — REPORT PATHS FIXED** (`d858aca99`, `e4bb7ac1e`).
   All report SQL now uses the nearest recorded rate. A pair with *no* recorded rate anywhere
   still converts at 1:1, and `ExchangeRate.rates_for` deliberately returns 1 with a log line
   (used by planning/balance cards such as emergency fund, debt summary, portfolio value).
   Treating "no rate at all" as unknown (exclude + flag) is the remaining product decision.
   `Holding#calculate_avg_cost` stays strict on purpose: a missing purchase-date rate makes the
   cost basis unknown rather than converted at 1.
3. **Goal funding double-counts shared accounts — FIXED** (`da62ce2bd`).
4. **Median/average stats differ from totals — FIXED** (`d858aca99`).
5. **Tax profile HRA mismatch — FIXED** (`7f17336be`, `3d3706b4c`).
6. **Unconverted capital gains silent — FIXED** (`c0d69c84d`).
7. **Statement email routing — DEFERRED.** An email with any PDF is still statement-only, so an
   alert body in the same mail is skipped. Importing both risks false alert rows from statement
   cover text; the current behaviour is also enshrined in
   `test/models/bank_alert/mailbox_sync_test.rb`. Needs a product decision.
8. **Provider accountable attributes too permissive — FIXED (hardening)** (`73c8f504f`).
9. **Single signed "Amount" statement column — DEFERRED.** `BankStatement::TableParser`
   still supports debit/credit columns only and silently drops those rows. Add it only when a
   real statement needs it; at minimum emit a `DebugLogEntry` when a detected table yields zero
   rows.
10. **Annual review sparse history — FIXED** (`fb999fb10`).

## Fourth-round findings investigated and deliberately NOT changed

- **Old-regime employer NPS (80CCD(2)) is hard-coded at 10% of Basic+DA** — the configs carry
  `old_government: 0.14` for government employees, but nothing reads it. Fixing it needs an
  employer-type input in the calculator UI (product/UI decision), so it is documented rather than
  guessed.
- **Transaction prefill is not capped at the statutory deduction limits** — it writes declared
  amounts ("what I spent/claimed"), and the calculator applies the caps; capping the declared card
  would change what the declared total means. Product decision.
- **Marginal relief may also cap tax on special-rate gains (111A/112A)** — the reviewer was unsure
  and it needs a chartered-accountant check, not a code change.
- **Pensioner/family-pension deduction config is unused** — feature gap, not a bug.
- **Comma-formatted numbers in calculator inputs** — the form uses `type=number` and the browser
  rejects commas; reachable only through direct API input, so no change.
- **TransactionPrefill includes transactions from disabled/excluded accounts** — intent unclear;
  needs a product decision before changing the scan.
- Blank-body non-statement mail is still skipped silently by the mailbox poller (no DebugLogEntry).
  Nothing is lost from the ledger (there is no alert text to import), but it is not reported.

## Third-round findings investigated and deliberately NOT changed

- **`Trade#converted_to_basis_currency` uses an exact-date rate** — NOT a bug. The method
  carries an explicit comment defending exact-date matching (no parity fallback, no nearest-rate
  lookback, absent/zero rate means "no figure"); the reviewer missed it. Keep as is.
- **Lateral FX joins cost two index probes per row** — correctness verified, performance not
  measured. Deferred until an `EXPLAIN ANALYZE` on a large family shows a problem; the cheapest
  mitigation is bounding the backward look or pre-aggregating rates per date.
- **`InvestmentStatement#period_return_trend` with no pre-period balance row** — flagged as
  needing a fixture; not proven, left alone.
- **`Budget::RolloverCalculator` household scoping** — flagged as unverified; needs a test that
  shows the stored carry depends on the viewer before changing anything.
- No IDOR / missing family scoping found; every controller sampled scopes through `Current.family`.

## Second-round findings investigated and deliberately NOT changed

- **Emergency fund / debt summary / portfolio value convert a missing rate at 1** — this is
  `ExchangeRate.rates_for`'s documented app-wide fallback (logged per missing currency). Fixing
  it means deciding how every card renders "value unknown"; leave it to that product decision.
- **`Goal#projection_end_amount` floors the projected end at today's balance** — the Goal
  projection Stimulus controller applies the same floor, so the annotation and the drawn line
  agree. Changing it changes product behaviour (a goal with net withdrawals would project a
  decline); not done without a decision.
- **80CCD(1) has no separate 10%-of-salary cap** — judged not a bug: 80CCD(1) shares the 80C
  ceiling, which the calculator already caps; the flat 50,000 cap on 80CCD(1B) is correct.
- **`RealisedGains` treats a listed debt ETF (fixed income, not `is_mutual_fund?`) as "other"
  rather than slab-taxed debt** — cannot be fixed from the current security metadata alone
  without misclassifying bonds; revisit with a proper asset-class rule.
- **ABS on signed period totals in family/category stats** — only wrong if a whole
  classification's net total flips sign in a period; no fixture proves it.

## How to run checks

```bash
cd /root/Sure-FinancialPlanning
set -a && source .env.test && set +a
RAILS_ENV=test bin/rails test
PARALLEL_WORKERS=1 RAILS_ENV=test bin/rails test:system   # run alone, not beside the unit suite
bin/rubocop
bin/brakeman --no-pager --quiet
```

The app uses Minitest, Mocha, VCR, Capybara/Selenium and Tailwind. Do not start a long-lived
Rails server for normal work. A single system test can be re-run directly with
`RAILS_ENV=test bin/rails test test/system/<file>.rb`.

## Starting an audit model in this session

`opencode-go/claude-haiku-5-5`, `opencode-go/glm-5.3-flash` and `opencode-go/hy4-preview`
work via `subagent` in this session. The opencode-go subscription catalogue exposes many more
models (MiniMax-M3, DeepSeek V4 Pro, Kimi K2.7 Code, ...) but the profile's subagent model
allow-list only admits those three, so other routes are rejected with "not allowed for this
Session" unless the profile allow-list is extended and a new top-level session is started.

Spawn a read-only reviewer (no writes, no test runs) with a prompt that names `HANDOFF.md`,
asks for severity / file:line / evidence / concrete fix / confidence, and requires findings to
be verified against the current source. A reviewer that is stopped mid-run leaves no report;
only complete reports should be actioned. All three reviewers this session had at least one
overstated finding, so verify before changing anything. Hy4 preview (reasoning: high) caught the
mailbox wedge regression introduced by our own cursor fix — a strong audit of the recent fix
batch is worth the token cost.

Worth a second look next time:

- the "no rate at all" policy across planning cards and charts;
- statement-email routing (finding 7) and the single signed Amount column (finding 9);
- debt-ETF classification in realised gains once security metadata is reliable;
- UID high-water mark for the IMAP poller;
- lateral FX join performance on a large family;
- period-return trend / budget rollover scoping (both need a proof fixture first);
- employer-type input for the 80CCD(2) old-regime government rate;
- whether the tax-prefill dict should be capped at statutory limits;
- marginal relief on 111A/112A special-rate tax (needs a CA check);
- TransactionPrefill account-status filter.

## Cautions

- Do not trust reviewer findings blindly; earlier reviews contained at least one incorrect
  surcharge claim, one incorrect import-protection claim and one incorrect "Trade exact-date rate
  is a bug" claim (the comment defending it was already there).
- Keep financial figures unchanged unless the bug is proven by a test/fixture.
- Preserve family tenancy and account-sharing boundaries.
- Do not include unrelated feature work in bug-fix commits.
