# Core performance audit — measured baseline and fix plan

Status: measured audit, **no application code changed**.
Date: 2026-11-28. Environment: development, demo family "Demo Family"
(30 accounts, 8,019 transactions, 8,404 entries, 27,773 balances, 3 securities,
7 rules, 9 goals, 1 budget, 1 on-chain wallet item, 0 provider connections).
Owner-facing summary: the app's pages are 0.2–1.6 s in development. Two things
dominate: a dev-only version lookup that shells out to git on every main page,
and the Wealth (financial planning) page, which runs 284 SQL queries per view.
The database itself is well indexed; no index change is needed at this data size.

---

## 1. How this was measured

* Server: a real Puma process (3 threads, as `config/puma.rb` defaults) on
  `127.0.0.1:3010`, booted through Rackup with the production-like middleware
  stack (see "Harness notes" below).
* Demo login: `user@example.com` / `Password1!`, authenticated with a curl
  cookie jar; no JavaScript was executed (server-rendered HTML times only).
* Per-request wall time, view time, ActiveRecord time and SQL count come from
  Rails 8.1's `Completed 200 OK in Xms (Views: ... | ActiveRecord: ... (N queries,
  M cached) | GC: ...)` log line. Per-query detail comes from
  `rack-mini-profiler` result JSON (query text, per-query ms, stack snippet,
  per-template timings) fetched from `/mini-profiler-resources/results`.
* "Warm" = 3 requests per page on a running server, median reported (a warm-up
  request precedes each page). "Cold" = fresh Rails process per page: boot,
  log in, then exactly one measured request that page (fragment caches empty).
* Numbers are single-machine dev measurements and vary ±30–50% run to run (GC,
  class reloading, dev view annotation, no eager load). Treat them as relative
  rankings, not production SLAs. The re-runs per page are in the appendix.
* Development has caching enabled (`tmp/caching-dev.txt` exists → in-memory
  cache, template caching on) and `active_record.verbose_query_logs=false`
  (deliberate, per `config/environments/development.rb`).

### Harness notes (environment problems found, not app-code fixes)

1. `bin/rails server` in this checkout returned **500 for every HTML page**
   during this audit: the dev-only `hotwire-livereload` middleware injects
   `javascript_include_tag "hotwire-livereload"`, and Propshaft cannot resolve
   that asset (`Propshaft::MissingAssetError: hotwire-livereload.js`), so the
   login page never renders a CSRF token. Measurements were therefore taken by
   booting the same app through Rackup (`config.ru`, `bundle exec rackup`),
   which makes `Hotwire::Livereload.enabled?` false and excludes only that
   dev-only middleware — the rest of the stack is the real app. This audit did
   not change any repo file (the harness lives in `/tmp/perf`). A teammate has
   since added an env-gated temporary initializer that removes the same
   middleware, so `DISABLE_LIVERELOAD=1 bin/rails server` should render pages
   normally; the results above are equivalent because the middleware is absent
   in both cases.
2. The shared workspace has an **unapplied migration** from another task
   (`db/migrate/*_create_bank_alert_ingestion.rb`), so development's
   "pending migration" error page 500s every request. Migrations must not be
   run here, so the harness makes `ActiveRecord::Migration.check_pending_migrations`
   a no-op for the measuring process only. The new table is unrelated to the
   pages measured.
3. Port 3000 is a docker proxy; port 3010/3011 were used for this audit.
   A server on 3020 belongs to another teammate.

---

## 2. Boot and first request

| Measurement | Before |
| --- | --- |
| Cold boot, `bin/rails runner` (bootsnap cache deleted) | **10.3 s** |
| Warm boot, `bin/rails runner` | **3.2 s** / 3.4 s |
| Server boot to "Listening" (`bin/rails server`) | **3.7 s** |
| First HTTP request after listen (`/up`) | 17 ms |
| First HTML page after listen (`/sessions/new`) | 82 ms (0 queries) |
| First authenticated request, ever (dashboard, cold caches) | **4.4 s**, 106 queries |
| First dashboard hit on a fresh-but-warm process | **1.8 s**, 103 queries |

Boot is dominated by Rails/gem loading (cold 10.3 s → warm 3.2 s is bootsnap
doing its job). No gems or initializers were identified as removable; the
first-page cost is dev lazy-loading (eager_load false), not an app defect.

---

## 3. Page measurements (warm medians, 3 runs; cold = fresh process, one hit)

| Page | Warm ms | Queries (uncached) | AR ms | Views ms | HTML KB | Cold ms (queries) | Hot spot | Proposed fix | Risk |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Dashboard `/` | **716** (711–1511) | 82 (61) | 34 | 614 | 796 | 1,849 (103) | Shared layout user menu; `_investment_summary` 14 queries / 49 ms; 796 KB HTML | Memoize version/commit sha (F1); preload investment summary data; shrink payload later | Low |
| Transactions p1 | **666** (621–836) | 55 (44) | 43 | 556 | 712 | 1,316 (92) | transfer-hint N+1 (`transaction.transfer` per row, ~10 queries); 712 KB HTML; layout menu | Add `:transfer` preload (F3); payload work later | Low |
| Transactions p2 | 581 | 50 (39) | 35 | 488 | 731 | — | same as p1 | same as p1 | Low |
| Transactions p50 | 574 | 50 (39) | 34 | 498 | 728 | — | same as p1 | same as p1 | Low |
| Transactions last page (802) | 590 | 50 (39) | 47 | 493 | 735 | — | same as p1 (pagination is O(page), correct) | same as p1 | Low |
| Transactions filtered (text "Delta") | 620 | 50 (39) | 30 | 512 | 735 | — | same as p1 | same as p1 | Low |
| Transactions filtered (date range) | 626 | 50 (39) | 30 | 531 | 736 | — | same as p1 | same as p1 | Low |
| Transactions filtered (account) | 495 | 41 (30) | 20 | 438 | 591 | — | same as p1 | same as p1 | Low |
| Accounts `/accounts` | **245** (231–509) | 81 (81) | 17 | 159 | 419 | 1,043 (82) | per-account N+1: 10× `account_providers` exists, 3× `syncs`, 3× logo attachments | Preload account_providers/syncs/logos for card list (F4) | Low |
| Wealth `/financial_planning` | **1,486** (1,237–1,640) | **284 (221)** | 188 | 1,065 | 670 | **3,257 (373)** | 104 exchange-rate lookups; 23× holdings cost-basis CTE; cards recompute aggregates | Batch/memoize FX + share cost-basis series (F2) | Medium-low |
| Reports `/reports` | **803** (778–1,238) | 199 (141) | 87 | 555 | 624 | 1,941 (235) | 26× `account_providers` exists, 14× attachments, 8× cryptos, 7× investments, 7× on-chain per account; 33 ms `MIN(entries.date)` scan | Preload report account collections (F4) | Low |
| Cash-flow JSON `/dashboard/cash_flow?...` | **41** | 15 (15) | 6 | 17 | 7 | 362 (19) | none material (single period query set) | none — already cheap | — |
| Imports `/imports` | **39** | 9 (9) | 2 | 20 | 98 | 266 (9) | none material | none — already cheap | — |

Page-level breakdown from rack-mini-profiler (warm):

* Dashboard: `Executing pages#dashboard` 833 ms; `users/_user_menu` 208 ms + 154 ms
  (two renders); `_investment_summary` 49.5 ms / 14 queries;
  `_net_worth_chart` 22 ms; `_balance_sheet` 30 ms.
* Transactions: `Executing transactions#index` 758 ms; `users/_user_menu` 121 + 111 ms;
  `transactions/_list` 124 ms; transfer-hint SQL 8 ms plus per-row transfer loads.
* Wealth: `Executing financialplanning#show` 1,602 ms; `_health_scorecard` 315 ms / 60 queries;
  `_fire_progress` 180 ms / 68 queries; `_savings_rate` 145 ms / 45 queries;
  `users/_user_menu` 137 + 124 ms; two eager-load trade queries 20.5 ms + 19.6 ms;
  one income-statement aggregate 53 ms.
* Reports: `Executing reports#index` 825 ms; `_investment_performance` 97 ms / 10 queries;
  `accounts/_logo` 10 ms + 7 ms each with its own attachments query.

---

## 4. Background / job-path benchmarks (`bin/rails runner`, read-only or rolled back)

| Path | Wall ms | Queries | Hot spot | Proposed fix | Risk |
| --- | --- | --- | --- | --- | --- |
| `Family::Syncer#child_syncables` (SyncAllProvidersJob → `family.sync_later` fan-out) | **207** | **27** | Reflects over all 27 provider-item associations and queries each one even when the family has zero connections | Skip associations with no rows; build the list once (class-level cache of syncable item classes) | Low-medium |
| `Family#transfer_match_candidates` (auto-match, whole family) | **55** | 1 | One 44 ms SQL over the full ledger; runs after every sync | Pass the already-supported `account:` for the just-synced accounts, or batch per sync window | Medium |
| `transaction_ids_with_transfer_candidates` (transaction page, 10 rows) | 27 | **19** | `transaction.transfer.present?` (`app/models/family/auto_transfer_matchable.rb:148`) lazy-loads the transfer per row (≈10 queries) on top of the page-scoped CTE and 3 plucks | Preload `:transfer` in the index includes (1 query total) | Low |
| `Account::ProviderImportAdapter#import_transaction` × 20 | 182 | **161** (**8.05/row**) | Per-row duplicate lookup, merchant lookup, entry + transaction inserts, balance/sync bookkeeping | Memoize per-account settings/merchant lookups; batch/import_many for alert/CSV batches | Medium |
| `find_duplicate_transaction` × 20 | 9.5 | 20 (1/row) | One query per candidate — expected, but compounds at 8/row above | Batch by page/date window | Low-medium |
| `GenerateRecurringOccurrencesJob` for a family with no series | 25 | 4 | Fan-out only; fine | none | — |
| Create 5 series + `OccurrenceGenerator#generate!` (rolled back) | 52 | 31 | Idempotent upsert via `insert_all`, one query per series | none at current scale | — |
| `Insight::GeneratorRegistry#generate_all` (8 generators) | **322** | 35 (24 cached), 203 ms SQL | Each generator builds its own `IncomeStatement`/`BalanceSheet`; nightly only | Share one statement set across generators (generators already accept injected statements) | Low |
| `Money#exchange_to` × 50 identical conversions | 28 | 3 uncached + 98 cached | Rails per-request query cache already dedupes identical lookups (good); distinct (pair, date) lookups still cost 1–2 queries each | Request-scoped memo by `[from,to,date]` + prefer `ExchangeRate.rates_for` batching for date ranges | Low |

Notes: demo family has no provider connections, no recurring series and no
insights, so the sync/importer/recurring/insight paths were exercised directly
with rolled-back synthetic rows rather than through a real provider account.
`auto_match_transfers!` itself measured 1.3 ms because the full candidate set was
already empty/cached; its real cost is the 55 ms candidate query above.

---

## 5. Top findings (before numbers, exact locations, why behaviour is unchanged)

### F1 — Every main page shells out to git 11–12 times (dev-only, biggest easy win)

`Sure.version` → `version_string` reads `.sure-version`; the file does not exist
in this checkout, so it falls back to `Sure.commit_sha`, which runs
`git rev-parse HEAD` **on every call** in non-production
(`config/initializers/version.rb:6–16`, shell-out at line 7).
`app/views/users/_user_menu.html.erb:37–40` calls `Sure.version` twice and
`Sure.commit_sha` twice; the menu is rendered in the layout twice
(`app/views/layouts/application.html.erb:78` mobile, `:107` desktop).
Measured with a `git` wrapper on PATH: **11 git subprocesses per dashboard /
reports request, 12 per transactions request, 0 on Accounts/Imports** (those two
use the `settings` layout, which has no user menu). Benchmark of the partial:
**49.2 ms/render → 1.1 ms when the sha/version is memoized**; i.e. roughly
**50–110 ms per page** on top of the render, in dev only (production reads
`BUILD_COMMIT_SHA`/`.sure-version` and never shells out).
Fix: memoize `commit_sha` (and `version_string`) for the process lifetime, or
generate `.sure-version` during setup/build. Displayed string is unchanged; it
only stops reflecting a commit made while the server keeps running (dev), which
is not user-visible behaviour. **Risk: low. Effort: 1 line.**

### F2 — Wealth page: 1.49 s and 284 queries per view (the slowest surface)

`/financial_planning` renders 23 cards over the same ledger. Three amplifiers:

* **104 exchange-rate lookups** (mean 0.2–7 ms each, 2 queries on a cache miss)
  from `ExchangeRate.find_or_fetch_rate`
  (`app/models/exchange_rate/provided.rb:16`): the exact-date query misses for
  many (pair, date) combinations and the nearest-rate fallback adds a second
  query. The demo DB stores zero rates, so every conversion doubles up. A batch
  API, `ExchangeRate.rates_for`, already exists and is used by the balance
  sheet — the planning paths should use it or memoize per `[from, to, date]` in
  the request.
* **23 executions of the holdings cost-basis CTE** (7.1 ms each, 99 ms total)
  from `FinancialPlanning::HoldingsCostBasisSeries`
  (`app/models/financial_planning/holdings_cost_basis_series.rb:92`). Memoisation
  is per instance, but the controller builds **two** `SavingsRate` instances
  (`app/controllers/financial_planning_controller.rb` current-month and YTD,
  lines 75–77), each creating its own series
  (`app/models/financial_planning/savings_rate.rb:241`). Share one series.
* **Card-level aggregate recomputation**: health scorecard 315 ms / 60 queries,
  FIRE progress 180 ms / 68, savings rate 145 ms / 45. The controller already
  shares `income_statement`/`balance_sheet`/`investment_statement`; the cards
  still ask for their own periods/aggregates. Consolidating the per-month
  period totals (they are already memoised *within* an instance) across cards is
  the medium-term win.

Behaviour is unchanged if each card reads the same numbers: batching/memoising
rates and sharing the same cost-basis series returns identical values for the
same request.

### F3 — Transactions index: transfer-hint N+1 (~10 extra queries per page)

`app/models/family/auto_transfer_matchable.rb:148` filters with
`transaction.transfer? || transaction.transfer.present?`. `transfer?` reads
`kind` (no query) but `transaction.transfer` lazy-loads one query per
non-transfer row. Measured: the hint helper alone costs **19 queries / 27 ms**
for a 10-row page; the same page reports 55 queries total. The page-scoped hint
SQL itself is already the optimised variant (comment at lines 169–176) — do not
redo that. Fix: add `:transfer` to the eager-loading list in
`app/controllers/transactions_controller.rb:29–50` so the hint method reads a
loaded association (1 query instead of ~10). Same hint results, just preloaded.
**Risk: low.**

### F4 — Per-account lazy loads on Accounts and Reports (10–26 duplicate queries)

* `/accounts`: 81 queries for 30 accounts, including **10×**
  `SELECT 1 FROM account_providers … LIMIT 1`, **3×** sync-status queries and
  **3×** Active Storage attachment queries. Sources: `Account::Linkable#linked?`
  (`app/models/account/linkable.rb:25–26`), `Account#provider`
  (`linkable.rb:38`), `Syncable#syncing?` (`app/models/concerns/syncable.rb:8–16`)
  and `accounts/logo` image helpers, called per card/row.
* `/reports`: 199 queries, including **26×** `account_providers` exists,
  **14×** attachments, 8× cryptos, 7× investments, 7× on-chain accounts.
  `build_investment_metrics` (`app/controllers/reports_controller.rb:510–533`)
  hands `investment_accounts.to_a` to the view, which renders
  `accounts/logo` per account (`app/views/reports/_investment_performance.html.erb:241`).

Fix: for the report/account collections, preload `account_providers`,
`syncs`, `with_attached_logo` and the `accountable` rows (AccountsController#index
already does this for manual accounts; the report path and the financekit/
on-chain sections do not). No query semantics change — the loaded data is the
same. **Risk: low.**

### F5 — The import path costs ~8 queries per imported transaction

This is the path the new Indian bank-alert importer will sit on, so it matters
even though current demo pages have no imports. Measured:
**20 × `import_transaction` = 161 queries, 182 ms** (8.05 queries and ~3.4 ms
SQL per row) in `app/models/account/provider_import_adapter.rb:37`, on top of
1 duplicate-detection query per row, plus merchant/entry/transaction/balance
writes. A 200-alert batch is therefore ~1,600 queries and multiple seconds.
Fixes, in order of value/risk: (a) memoize account/provider/settings lookups
once per adapter/account instead of per row; (b) batch duplicate detection for a
batch of alert rows (one date-window query, like the existing
`transfer_match_candidates` pattern) rather than one per row; (c) use
`insert_all`/bulk paths for entries/transactions where the importer already
owns dedupe. Coordinate with the importer owner; behaviour must stay
idempotent per external id. **Risk: medium.**

### Secondary (measured, lower priority)

* `Family::Syncer#child_syncables`: 207 ms / 27 queries per family sync, even
  with zero provider items — it asks every provider-item association for its
  syncable rows. Skip empty associations (count once in SQL or check
  `exists?`); this shortens every `SyncAllProvidersJob` and AutoSync run.
* `Insight::GeneratorRegistry`: 322 ms / 35 queries nightly; share one
  `IncomeStatement`/`BalanceSheet` set across the 8 generators (they already
  accept injected statements), saving most of the 24 cached/11 uncached
  statement queries. Low value, low risk.
* Page payload: Dashboard 796 KB, Transactions 712–736 KB, Wealth 670 KB,
  Reports 624 KB HTML. Contributors: duplicated inline scripts (a 6.9 KB
  sidebar script and a 3.0 KB script appear twice on the same page), a 19 KB
  importmap, 250–280 inline SVG icons per page, and large `data-*` JSON
  attributes (6.9 KB Sankey data twice on the dashboard; 17.6 KB on reports).
  Worth a separate payload pass (SVG sprite / script dedupe / JSON endpoints),
  but it does not affect server ms much and is higher UI risk — do it later.

---

## 6. Already optimised — do not redo

* **Database indexes are comprehensive** for the measured queries:
  `entries(account_id, date)`, partial `entries(currency, amount, date, account_id)`
  for transfer matching, `entries(entryable_type, entryable_id)`,
  `balances(account_id, date DESC)` unique `(account_id,date,currency)`,
  holdings `(account_id, security_id, date, currency)`, `exchange_rates`
  unique `(from_currency,to_currency,date)`, `syncs(syncable_type,syncable_id,created_at,id)`,
  `account_providers(account_id,provider_type)` unique, insights and
  recurring-occurrence indexes. `EXPLAIN (ANALYZE)` on the two slowest
  aggregates shows sequential scans over ~8 k rows finishing in **5–6 ms**
  (`entries` 13 MB, `transactions` 6.7 MB); no index is missing at this size.
* **Transaction list** already eager-loads entry→account, category, merchant
  logo attachment, tags and both transfer legs; pagination is Pagy with a
  whitelist (`safe_per_page`); the transfer-hint query is deliberately
  page-scoped instead of ledger-wide; the uncategorized count is cached.
* **Dashboard/Wealth/Reports controllers** build `income_statement`,
  `balance_sheet` and `investment_statement` once per request and pass them to
  POROs (wealth controller comment records this as a previous optimisation);
  `TaxLots` is built once and shared by the two tax cards.
* **Fragment caching is live** (dev cache store is enabled): the account
  sidebar tabs are cache-read and only rewritten when the account/share
  signature changes; `update_dashboard_preferences` and widget visibility are
  persisted, so hidden widgets are not rendered.
* **Batch FX API exists**: `ExchangeRate.rates_for` (single query per
  date/currency set) is already used by the balance sheet and holdings cost
  basis; use it rather than adding a new mechanism.
* **Background work is already asynchronously queued** (Sidekiq, unique jobs,
  nightly cron, insights gated to opted-in families), and `AutoSync` runs at
  most once per family per day.
* Per-request **query cache** already dedupes identical SQL (e.g. 50 identical
  FX conversions → 3 uncached + 98 cached), so repeated identical lookups are
  not a problem by themselves — only *distinct* repeated computations are.

---

## 7. Ordered fix plan (all behavior-preserving)

| # | Change | Files | Expected win | Effort | Risk |
| --- | --- | --- | --- | --- | --- |
| 1 | Memoize `Sure.commit_sha`/`version_string` (or generate `.sure-version` at setup) | `config/initializers/version.rb:6–16` | ~50–110 ms and 10–12 subprocesses off every dashboard/transactions/wealth/reports request (dev) | 10 min | Low |
| 2 | Preload `:transfer` for the transactions page | `app/controllers/transactions_controller.rb:29–50` | ~10 queries off each transaction page (55 → ~45) | 15 min | Low |
| 3 | Preload `account_providers`, `syncs`, logos and `accountable` for report/account collections | `app/controllers/reports_controller.rb:510–533`, `accounts_controller.rb` list sections, report partials | 30–60 queries off `/reports` (199 → ~140–160), ~5–10 off `/accounts` | 1–2 h | Low |
| 4 | Share one `HoldingsCostBasisSeries` across the two `SavingsRate` instances | `app/controllers/financial_planning_controller.rb:75–77`, `app/models/financial_planning/savings_rate.rb:241` | ~10–12 cost-basis CTEs (~80–100 ms) off Wealth | 30 min | Low |
| 5 | Request-scoped FX memoisation + use `ExchangeRate.rates_for` for planning date ranges | `app/models/exchange_rate/provided.rb:16`, planning cards | up to ~100 queries off Wealth (284 → ~180–200), meaningful ms | 2–4 h | Medium-low (must keep nearest-rate/provider fallback semantics) |
| 6 | Importer: per-account memoisation + batched duplicate detection | `app/models/account/provider_import_adapter.rb:37` + importer call sites | 8 queries/row → ~2–3; keeps a 200-alert batch responsive | 4–8 h, coordinate with importer owner | Medium |
| 7 | `Family::Syncer#child_syncables`: skip empty provider associations | `app/models/family/syncer.rb:36–51` | 207 ms / 27 queries → near-zero on families with no connections | 1 h | Low-medium |
| 8 | Ops: run `ANALYZE` after seeding/bulk imports (planner stats are currently empty: `pg_stat_user_tables.n_live_tup=0` for entries/transactions/balances despite rows) | deployment/import task | keeps plans correct as the ledger grows; no query change | 5 min | Low |
| 9 | (Later) HTML payload pass: dedupe inline scripts, SVG sprite, move large chart JSON to async endpoints | layouts/partials | 100–250 KB per page | days | Medium (UI) |
| 10 | (Optional) share statements across insight generators; consolidate Wealth card aggregates | `app/models/insight/generator_registry.rb`, planning cards | 100–200 ms nightly / up to ~300 ms Wealth | 1–2 days | Medium |

Suggested order of validation: 1 → 2 → 4 → 3 → 5, re-running the same harness
after each step; 6–7 belong with the importer work; 8 is an operational habit.

---

## Appendix A — raw warm runs (ms, in order)

| Page | Run 1 | Run 2 | Run 3 |
| --- | --- | --- | --- |
| Dashboard | 1511 | 716 | 711 |
| Transactions p1 | 836 | 621 | 666 |
| Transactions p2 | 556 | 581 | 661 |
| Transactions p50 | 669 | 535 | 574 |
| Transactions p802 | 623 | 557 | — |
| Transactions filter text | 565 | 620 | 711 |
| Transactions filter date | 696 | 626 | 566 |
| Transactions filter account | 504 | 479 | 495 |
| Accounts | 509 | 231 | 245 |
| Wealth | 1640 | 1486 | 1237 |
| Reports | 1238 | 778 | 803 |
| Cash flow JSON | 42 | 41 | 39 |
| Imports | 52 | 38 | 39 |

## Appendix B — cold first-hit runs (fresh process per page)

| Page | Total ms | Queries (cached) | Views ms | GC ms | HTML KB |
| --- | --- | --- | --- | --- | --- |
| Dashboard | 1849 | 103 (24) | 1019 | 403 | 815 |
| Transactions | 1316 | 92 (16) | 801 | 297 | 729 |
| Accounts | 1043 | 82 (0) | 301 | 266 | 431 |
| Wealth | 3257 | 373 (69) | 2188 | 996 | 686 |
| Reports | 1941 | 235 (61) | 731 | 439 | 639 |
| Cash-flow JSON | 362 | 19 (0) | 155 | 102 | 7 |
| Imports | 266 | 9 (0) | 86 | 70 | 102 |

## Appendix C — benchmark replication

All measurements are repeatable with the demo data and commands in this doc:
run the Rails app on a spare port, `GET /sessions/new`, extract
`authenticity_token`, `POST /sessions` with the demo credentials, keep the
cookie jar, then time requests with `curl -w` and parse the Rails
`Completed …` line; per-query detail from
`/mini-profiler-resources/results?id=<X-MiniProfiler-Ids>` with
`X-Requested-With: XMLHttpRequest`. Job benchmarks use `bin/rails runner`
with an `sql.active_record` subscriber; any write path is wrapped in a
transaction that is rolled back.
