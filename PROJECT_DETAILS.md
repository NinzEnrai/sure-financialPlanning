# PROJECT DETAILS — Sure Finance (NinzEnrai/sure-financialPlanning)

Comprehensive context document. Last updated: 2027-01-02.

**Resuming? Read §54 first.** It records the upstream merge and deployment now
live on CT105, the migration rename, encryption backfill and deployment
record; the app was deployed on 2027-01-02 from main at `72ffa40c5`. §53 records the
Ignore all action on bank alerts needing attention. §52 covers full bank
narration as the transaction name;
§51 records the removal of automatic PDF attachment ingestion from bank emails;
the manual **Parse a statement offline** box and offline parser stay. §50
covers the prior API, import, sync, planning and goal fixes, §49 the test-suite
trim, and §46 the detailed roadmap, review and handoff artifacts.
Sections H1 onwards are dated logs, kept because the mistakes in them were
expensive to rediscover.

## 0. How to read this document

| Section | What it holds | Status |
| --- | --- | --- |
| §1–§18 | Identity, stack, deployment, models, API, file map | Reference. Accurate except where §23 says otherwise. |
| §19 | Stub pointing at §22 | — |
| §21 | Superseded pending list, plus what is genuinely still open | Live |
| §22 | **Master gotcha list** — read before touching anything | Live |
| §23 | Current state, the tax phase plan, owner actions | **Start here** |
| §46 | Current state as of 2026-12-30: mobile/ADHD roadmap, performance, AU email and PDF import | Reference |
| §47 | 2026-12-30 optimization and bug-fix pass | Reference |
| §48 | 2026-12-30 second parallel optimization pass: reports, bills, sidebar, transactions | Reference |
| §49 | 2026-12-31 follow-up bug fixes and test-suite trim | Reference |
| §50 | 2026-12-31 extended API, import, sync, planning and goal bug audit | Reference |
| §51 | 2027-01-02 bank-email PDF ingestion removed; manual offline parse kept | Reference |
| §52 | 2027-01-02 full bank narration as the alert transaction name | Reference |
| §53 | 2027-01-02 Ignore all for bank alerts needing attention | **Start here** |
| §54 | 2027-01-02 upstream main merged, verified and deployed on CT105; migration/backfill notes | **Start here** |
| H1 | Log: 2026-10-25 — wealth graph fix, INR formatting half-wired | History |
| H2 | Log: 2026-10-25 later — INR complete, price providers wired | History |
| H3 | Log: 2026-10-26 — production Zerodha bring-up, six bugs | History |

Housekeeping on 2026-10-26: the historical logs were renumbered H1/H2/H3 because three
sections had been called §20, two §21 and two §22; the 41-item gotcha list in §19 was
deleted as a verbatim duplicate of §22's fuller copy; §22 was deduplicated from 50 to 44
entries and regrouped by area; and three stale claims were corrected — "uncommitted,
nothing pushed", "do not enable Yahoo Finance", and the old `jarvis.` callback URL.

## 1. Identity

- Repo: https://github.com/NinzEnrai/sure-financialPlanning
- Upstream: https://github.com/we-promise/sure (community fork of Maybe Finance)
- License: AGPLv3
- Framework: Ruby on Rails 8.1 (CT105 runs Ruby 3.4.13 since the 2027-01-02 deployment)
- Stack: PostgreSQL 16, Redis 7, Sidekiq, Propshaft + Importmap (no JS bundler), Tailwind CSS v4, Stimulus, Turbo
- Auth: session cookies, Current.user / Current.family (never current_user)
- Multi-tenant: family_id scoping everywhere; Current.family

## 2. What Was Built (34 commits ahead of upstream, all pushed)

### Commit 1: 8bbd3be2e — Complete Zerodha Kite Connect integration
- Promoted out of wip/ into app/; migrations re-dated 20261013000100/20261013000200
- api_key/api_secret columns removed from DB (env vars instead)
- 4 missing concerns written (Provided, Unlinking, Importer, KiteAccount)
- Provider::KiteAdapter registered
- Routes, locales, views, Family::KiteConnectable, Settings>Providers panel wired
- KiteItem no longer includes Syncable; includes Encryptable
- KiteItem::Importer calls schedule_balance_syncs (0.0-balance fix)
- KiteItem#destroy_later uses DestroyableLater concern (was hand-rolled, didn't restore on enqueue failure)
- Credentials from env, not DB (pg_dump safety)
- Deleted Syncer + SyncCompleteEvent (dead code)
- Kite verified live: user LBS596, 15 equity + 3 MF holdings, balances ₹68,692.57 + ₹102,611.42

### Commit 2: 812eee982 — Count invested money as savings in the planning split
- FinancialPlanning::SavingsRate rewritten: invested, expenses, cash_savings, savings, percent (cash/income), total_percent (savings/income)
- IncomeStatement::InvestmentContributionsTotal query (reuses ScopedTransactionsQuery)
- New: FinancialPlanning::HoldingsCostBasisSeries — per-account latest date, FX-converted
- Two measures (recorded transfers + holdings cost basis delta), larger wins, never summed
- Cost basis (not market value) so price moves don't fake investing
- Expenses subtracts only recorded contributions (holdings-derived was never in expenses)
- Caps invested at income when income positive
- 41 model tests + 9 controller tests green

### Commit 3: 006a72bbf — Compound calculator sliders + FIRE assumptions form
- WealthProjector: growth_rate override, growth_rate_pct routes through override, final_balance_money, monthly_contribution_money
- projection endpoint accepts monthly_contribution + growth_rate_pct (BigDecimal, not Float)
- compound_calculator_controller.js — sliders, debounce, stale discard, fetch, render chart
- wealth_projection_chart_controller.js — added render() method
- FIRE assumptions form wired (withdrawal rate + growth rate)
- Fixed: growth_rate_pct was reading planning_setting directly, ignoring slider override
- Fixed: annuity term at zero growth (0/0 → NaN blanked chart)
- Fixed: positive_param parses as BigDecimal not Float (Float#to_s("F") raised)

### Commit 4: 98b0f0076 — Savings rate chart (solid + dashed)
- savings_rate_chart_controller.js — dual series, zero reference line, tooltip
- _savings_rate.html.erb — 12-month chart
- Fixed: BigDecimal → string in JSON made d3.max compare lexicographically → NaN. Fixed with toRate() coercion + server-side to_f
- locale keys for chart

### Commit 5: 1e8b845a3 — Bucket picker (category → needs/wants/savings)
- _bucket_picker.html.erb — disclosure with per-category select, auto-submit
- BudgetAnalyzer#bucketed_categories — all family categories, spending ones first
- update_bucket action: supports reset (deletes override key, not sentinel)
- PlanningSetting::RESET_BUCKET = "__default__"
- locale keys

### Commit 6: ad59913e3 — FIRE assumptions form and variants, incl. Coast FIRE
- Migration: fire_variant (string, default "standard"), fire_target_year (integer)
- PlanningSetting::FIRE_VARIANTS: lean/coast/barista/standard/fat with withdrawal rates
- FireProgress: coast_fire?, target_year, target_date, months_until_target_date, projected_balance_at_target_date, coast_on_track?
- WealthProjector: balance_after_months, balance_after_months_money (for Coast FIRE)
- _fire_progress.html.erb: variant select, target year (coast only), pill, coast rows
- fire_variant_controller.js — show/hide target year field
- Coast FIRE uses target YEAR (not age) — no birth date in schema, and age drifts
- locale keys for variants

### Commit 7: 966c6c82f — Cache-busting headers + PROJECT_DETAILS.md
- Cache-Control: no-store on financial_planning show + projection
- PROJECT_DETAILS.md added

### Commit 8: d94a8850f — Auto-deploy script + git hook
- bin/deploy — one-command deploy (pull, assets, migrate, restart)
- .githooks/post-merge — auto-runs bin/deploy after git pull
- core.hooksPath activation

### Commit 9: 0b6d57e57 — Donut pie chart + projection UX
- _budget_analyzer.html.erb — donut chart (replaces bar + progress bars)
- compound_calculator_controller.js — loading indicator, console.warn if chart not found
- _wealth_projector.html.erb — larger outcome figure, slider hint
- en.yml — slider_hint locale key

### Commit 10: b1065fc55 — Yahoo Finance hang risk reduction
- max_retries: 5 → 2
- retry_interval: 1.0 → 0.5
- timeout: 10 → 5 (all three Faraday clients)
- nil-guards in fetch_security_price and fetch_security_prices

### Commit 11: 68ff97df5 — Yahoo Finance test defaults update
- Updated test expectations to match new defaults

### Commit 12: a8375ff02 — Update PROJECT_DETAILS.md
- Updated with complete project status

## 3. Deployment Environment (LXC bare metal)

- Host: Proxmox LXC, hostname `sure`, IP 192.168.1.100
- Public URL: finance.lan (reverse proxy on another machine)
- App path: /opt/sure (NOW a git clone after conversion)
- Env file: /etc/sure/.env
- DB: postgres on 127.0.0.1, sure_production, user sure_user
- Redis: 127.0.0.1:6379
- Ruby: rbenv 3.4.13 at /root/.rbenv (deployed 2027-01-02)
- Web: puma 7.2.5 on 0.0.0.0:3000 (systemd `sure.service`, Restart=always)
- Worker: sidekiq 8.0.5 (systemd `sure-worker.service`)
- Gems: vendor/bundle (544MB, BUNDLE_DEPLOYMENT=1, BUNDLE_WITHOUT=development)
- Memory: ~385MB RSS for puma
- Build packages: build-essential libpq-dev git pkg-config libyaml-dev
- Tailwind v4.1.8, poppler-utils, libvips, jemalloc

### systemd units
- sure.service: ExecStartPre=/opt/sure/bin/rails db:prepare, ExecStart=/opt/sure/bin/rails server
- sure-worker.service: ExecStart=/opt/sure/bin/bundle exec sidekiq -e production
- EnvironmentFile=/etc/sure/.env
- RAILS_ENV=production, BUNDLE_DEPLOYMENT=1, BUNDLE_WITHOUT=development

### Critical env vars
- SECRET_KEY_BASE (must not change between deploys)
- POSTGRES_USER, POSTGRES_PASSWORD, POSTGRES_DB, DB_HOST, DB_PORT
- REDIS_URL
- KITE_API_KEY, KITE_API_SECRET
- EXCHANGE_RATE_PROVIDER=frankfurter (was yahoo_finance — WRONG, fixed)
- SECURITIES_PROVIDER=yahoo_finance (price quotes, separate from FX)
- RAILS_SERVE_STATIC_FILES=true (was missing — caused broken UI)

### db:prepare trap
- db:prepare loads db/schema.rb when DB is empty, stamping schema_migrations without running
- Always verify with db:migrate:status after deploy

### Deploy procedure (now automated)
```bash
cd /opt/sure && git pull origin main
# bin/deploy runs automatically via post-merge hook
# Or run manually: bin/deploy
```
bin/deploy does: pull, tailwindcss:build, assets:precompile, db:migrate, restart both services, smoke test

## 4. Architecture Overview

### Financial Planning
- Route: /financial_planning (preview feature, requires preview_features_enabled)
- Controller: FinancialPlanningController
- Partials: _savings_rate, _budget_analyzer, _bucket_picker, _fire_progress, _wealth_projector, _emergency_fund, _debt_summary, _health_scorecard, _portfolio_return, _goal_funding, _allocation, _cash_flow_forecast, _coaching, _data_confidence, _tax_readiness
- Models: SavingsRate, BudgetAnalyzer, FireProgress, WealthProjector, HoldingsCostBasisSeries, EmergencyFund, DebtSummary, HealthScorecard, PortfolioReturn, GoalFunding, PortfolioAllocation, CashFlowForecast, BehaviouralNudges, DataConfidence, TaxReadiness, HouseholdMember, InsurancePolicy, ProtectionGap, AnnualReview, RetirementStressTest, FeeAudit, EstateItem
- Console tradebook: Portfolio::ConsoleTradebook imports the Zerodha Console CSV (ISIN/ticker resolution, idempotent, dry-run capable) via POST /financial_planning/import_tradebook; the tax-readiness card carries the upload form.
- Tax profile: TaxProfile (one per person; regime + declared 80C/80D/NPS/HRA/home-loan amounts) edited from the admin-only Tax profile card at PATCH /financial_planning/tax_profile. Declared inputs only — no tax is computed.
- Tax layer: Portfolio::TaxLots (FIFO over trades with fee capitalisation, split adjustment and unknown-origin flagging), FinancialPlanning::RealisedGains (current-year sales converted at their transaction dates; 365-day long-term for domestic listed equity, 730 for foreign/unlisted, debt funds slab-taxed) and FinancialPlanning::CapitalGainsEstimate (per account owner; short-vs-long set-off, Indian ₹1.25 lakh LTCG exemption, carried-forward losses, slab bucket for debt funds) and FinancialPlanning::TaxHarvesting (open lots marked to the latest price, unrealised-loss candidates and the offset they could provide). The cards state plainly that these are estimates for a CA to review, not tax calculations.
- Household routes: /financial_planning/household_members (create/update/destroy, preview-gated); the card lists people, ages and dependants, and each person can be edited in place
- Estate register: EstateItem (will/nomination/executor/guardian/document with status and review date) edited via /financial_planning/estate_items (create/update/destroy); a checklist, not legal advice.
- Fee audit: FinancialPlanning::FeeAudit totals trade fees over a trailing year, converts at each trade's date and reports them as a share of the portfolio; it states that expense ratios and advisory fees are not recorded.
- Protection routes: /financial_planning/insurance_policies (create/destroy, preview-gated); the Protection card lists cover, premiums and renewals, compares life cover with 10x recorded annual income, and feeds the health scorecard's protection check
- Review route: GET /financial_planning/review renders the annual review (net-worth movement, savings rate, protection, goals, checks and priorities); PATCH /financial_planning/mark_reviewed stores planning_settings.last_reviewed_on
- Goal priority: goals.priority (high/medium/low, default medium) orders the goal-funding card; it never changes a goal's maths
- Goal inflation: goals.inflation_pct (0-50, optional) makes the goal-funding card plan against the future-rupee target; the goals page keeps the nominal figure
- Risk profile: planning_settings.risk_profile (conservative/moderate/aggressive, optional) frames the allocation card's conventional equity range, flags how far the current mix sits from it, and (outside the band) computes the tax-unaware amount to move back to the middle of the range
- Protection card also counts adults (self/spouse/partner) with life cover attached, treating a household-wide policy as covering everyone
- Advisory framework and feature roadmap: docs/financial-planning/advisory-framework.md
- Plain-language module guide (what each card answers, what is editable, how to verify): docs/financial-planning/README.md
- PlanningSetting model: buckets, category_buckets, fire_variant, fire_target_year, fire_withdrawal_rate_pct, annual_growth_rate_pct, emergency_target_months, retirement_age, needs/wants/savings_target_pct (must total 100), risk_profile, last_reviewed_on

### Kite/Zerodha
- 10th investment provider in Settings > Providers
- Models: KiteItem, KiteAccount, KiteItem::Importer/Provided/Unlinking
- Provider: Provider::KiteAdapter, Provider::Kite::HoldingsSync, MutualFundSync
- Controller: Kite::CallbacksController, Settings::KiteConnectionsController
- Routes: /kite/callback, /settings/kite_connections
- Credentials from env vars (KITE_API_KEY, KITE_API_SECRET)
- Daily manual login, no stored credentials/TOTP
- Not Syncable-scheduled (cron instead)

### Design System
- Functional tokens only: bg-container, text-primary, border-primary, bg-warning/10, text-destructive
- No raw Tailwind palette classes or hex literals
- DS::* primitives: Card, Pill, ProgressBar, Disclosure, Note, DetailRow, etc.
- icon helper, never lucide_icon directly
- t() for all user-facing strings
- Scale tokens, not arbitrary px

## 5. Key Models

### FinancialPlanning::SavingsRate
- income, invested, expenses, cash_savings, savings
- percent (cash/income), total_percent (savings/income)
- monthly_series(months:), trailing_rate(months:), average_monthly_savings(months:)
- invested = max(recorded transfers, holdings cost basis delta), capped at income

### FinancialPlanning::HoldingsCostBasisSeries
- Per-account latest date (not shared date)
- Converts to family currency via ExchangeRate.rates_for
- Falls back to rate=1 with logged warning if no rate found

### FinancialPlanning::BudgetAnalyzer
- 3 buckets: needs, wants, savings
- TARGET_SHARE_PCT: needs 50%, wants 30%, savings 20%
- Category → bucket via PlanningSetting#bucket_for (prefers override)
- buckets, spend_by_category, unassigned_categories, bucketed_categories
- on_track? (needs/wants are ceilings, savings is floor)

### FinancialPlanning::FireProgress
- Target = average annual expenses / withdrawal rate
- Variants: lean (3.3%), coast (4.0%, target_year), barista (6.5%), standard (4.0%), fat (3.0%)
- Coast FIRE: target year, projected balance at target date, coast_on_track?
- percent, bar_percent (capped 100), remaining, achieved?, months_to_target
- Simulator uses WealthProjector

### FinancialPlanning::WealthProjector
- 10-year projection from current net worth
- opening_balance, monthly_contribution, growth_rate
- points (year 0 = today, years 1-10)
- final_balance, monthly_contribution, growth_rate_pct
- months_to_target(target) — geometric closed form
- balance_after_months(months) — for Coast FIRE
- growth_rate_pct handles zero growth (annuity term becomes annual * offset)
- growth_rate override from caller (for calculator)

### PlanningSetting
- BUCKETS = %w[needs wants savings]
- TARGET_SHARE_PCT = { "needs" => 50, "wants" => 30, "savings" => 20 }
- DEFAULT_BUCKETS: category i18n key → bucket mapping
- category_buckets: JSONB overrides keyed by category id
- bucket_for(category, key:): prefers override, falls back to default
- bucket_override?(category)
- FIRE_VARIANTS, DEFAULT_FIRE_VARIANT = "standard"
- fire_variant, fire_target_year, fire_withdrawal_rate_pct, annual_growth_rate_pct
- fire_target_money(annual_expenses), fire_multiple, growth_rate
- coast_fire?, needs_target_age? (now needs_target_year?)
- RESET_BUCKET = "__default__"

### KiteItem
- includes Provided, Unlinking, Encryptable (NOT Syncable)
- filter_attributes on api_key/api_secret
- has_many :kite_accounts (dependent: :destroy)
- scopes: active, syncable, ordered, needs_update
- destroy_later via DestroyableLater concern
- status: requires_update, etc.

## 6. Frontend Architecture

### JS Controllers (new/modified)
- compound_calculator_controller.js — sliders, debounce, stale discard, fetch, render chart
- savings_rate_chart_controller.js — dual series (solid + dashed), zero reference line, tooltip
- fire_variant_controller.js — show/hide target year field
- wealth_projection_chart_controller.js — modified: added render() method for calculator
- auto_submit_form_controller.js — reused for bucket picker

### Design System
- Functional tokens only: bg-container, text-primary, border-primary, bg-warning/10, text-destructive
- No raw Tailwind palette classes or hex literals
- DS::* primitives: Card, Pill, ProgressBar, Disclosure, Note, DetailRow, etc.
- icon helper, never lucide_icon directly
- t() for all user-facing strings
- Scale tokens, not arbitrary px

## 7. API Endpoints

### Financial Planning
- GET /financial_planning — show (HTML, preview-gated)
- GET /financial_planning/projection — JSON: years, balances, balance_labels, final_balance, final_balance_label, monthly_contribution, growth_rate_pct, currency
- PATCH /financial_planning/bucket — params: category_id, bucket
- PATCH /financial_planning/setting — params: planning_setting[fire_variant, fire_target_year, fire_withdrawal_rate_pct, annual_growth_rate_pct]

### Kite
- GET /kite/callback — receives request_token from Zerodha
- Settings::KiteConnectionsController — require_admin!, no credential form
- Settings::ProvidersController — kite panel

## 8. Environment Variables

### Required (LXC)
- KITE_API_KEY=<redacted — see /etc/sure/.env>
- KITE_API_SECRET=<redacted — see /etc/sure/.env; rotate, see §12>
- EXCHANGE_RATE_PROVIDER=frankfurter (without this, all currencies convert at rate 1)
- SECRET_KEY_BASE (must not change between deploys)
- POSTGRES_USER, POSTGRES_PASSWORD, POSTGRES_DB, DB_HOST, DB_PORT
- REDIS_URL
- RAILS_SERVE_STATIC_FILES=true (was missing — caused broken UI)

### Optional
- SECURITIES_PROVIDER=yahoo_finance (price quotes — hangs, avoid for now)
- YAHOO_FINANCE_MAX_RETRIES (default 2, was 5)
- YAHOO_FINANCE_RETRY_INTERVAL (default 0.5, was 1.0)
- TWELVE_DATA_API_KEY
- OPENAI_ACCESS_TOKEN, OPENAI_URI_BASE, OPENAI_MODEL
- OIDC_CLIENT_ID, OIDC_CLIENT_SECRET, OIDC_ISSUER
- WEBAUTHN_RP_ID, WEBAUTHN_ALLOWED_ORIGINS

## 9. Database

### Migrations
- 20261013000100_add_indian_market_support.rb
- 20261013000200_create_kite_items_and_accounts.rb
- 20261014000100_add_fire_variant_to_planning_settings.rb

### Schema changes
- planning_settings: +fire_variant (string, default "standard", not null), +fire_target_year (integer, nullable)
- planning_settings: +category_buckets (jsonb, default {})
- kite_items table: api_key/api_secret columns REMOVED (env vars instead)
- kite_items: +scheduled_for_deletion, +access_token, +status, etc.
- kite_accounts table
- account_provider_id on holdings
- provider Securities provider support (Indian market)

### Critical trap
db:prepare loads db/schema.rb instead of running migrations when DB is empty — stamps schema_migrations without running. Always verify with db:migrate:status.

## 10. Tests

- Minitest + fixtures (not RSpec, except rswag for OpenAPI)
- Financial planning: 87 tests, 248 assertions, 0 failures
- Kite: kite_item_test, kite_account_test
- Full suite: 11,673 runs, 53,600 assertions
- 8 pre-existing failures (all Windows CRLF or Snaptrade float precision)
- My work introduced 0 new failures

## 11. Known Issues / Gotchas

1. Docker crashes (ENOMEM) — host memory
2. Tailscale serve config lost on restart
3. db:prepare stamping trap
4. Kite tokens day-scoped; stuck pending Sync blocks sync_later forever
5. EXCHANGE_RATE_PROVIDER must be set or silent rate-1 conversion
6. Family#balance_sheet memoizes per user and survives reload
7. Windows CRLF: core.autocrlf=true, .gitattributes doesn't cover *.pdf/*.tt
8. Yahoo Finance price provider hangs (>15 min)
9. XIRR + Indian capital gains blocked (need Zerodha Nextra for history)
10. Family currency was USD, switched to INR
11. /opt/sure is now a git clone (was tarball)
12. sure.creds is plaintext with DB password (security concern)
13. /opt/sure-old is a March 2026 deploy (Rails 7.2) — NOT a valid rollback
14. 512MB hosts: demo data generator OOMs
15. KiteItem#destroy_later was hand-rolled and didn't restore on enqueue failure — fixed
16. Compound calculator's growth_rate_pct was reading planning_setting directly — fixed
17. Savings rate chart NaN from BigDecimal→string in JSON — fixed
18. Wealth projection chart render() method added for calculator
19. Family#balance_sheet memoization survives reload — noted but not fixed
20. Yahoo Finance fetch_cookie_and_crumb makes requests that may hang
21. Reverse proxy at finance.lan caches aggressively — cache-busting headers added
22. SECURITIES_PROVIDER=yahoo_finance is set (price quotes, separate from FX) — may hang

## 12. Security Notes

- Kite credentials in env vars, not DB (pg_dump captures columns)
- .env.local is gitignored
- .env.local.example is clean (no secrets)
- api_secret was briefly in chat and .env.local.example — reverted, rotation recommended
- filter_attributes on KiteItem for api_key/api_secret
- Family tenancy preserved everywhere
- X-Api-Key auth pattern for API endpoints
- Brakeman clean (0 errors, 0 warnings)
- RuboCop clean on touched files
- Postgres password was exposed in chat and now also in this file's git history — rotate it and keep it only in /etc/sure/.env
- .env.example updated with Kite config documentation

## 13. What's NOT Built Yet

- Customisable 50/30/20 targets (only category assignment, not target %)
- XIRR + Indian capital gains (blocked on Zerodha Nextra)
- Visual verification of savings split by user (needs preview_features)
- Yahoo Finance full integration (reduced hang risk, needs testing)
- XIRR/tax UI (Portfolio::Xirr exists but isn't wired)
- Price history UI (Security::Price exists but no view)
- Document EXCHANGE_RATE_PROVIDER in .env.local.example

## 14. External Services

- Zerodha Kite Connect (broker API, daily manual login)
- Frankfurter (FX rates, free, keyless) — NOT the same as SECURITIES_PROVIDERS
- Yahoo Finance (securities prices — hangs, avoid for now)
- OpenAI-compatible LLM endpoint (optional)
- SimpleFIN, Plaid, SnapTrade (other providers, pre-existing)
- Twelve Data (default securities provider)

## 15. File Structure (key paths)

app/
  controllers/financial_planning_controller.rb
  controllers/kite/callbacks_controller.rb
  controllers/settings/kite_connections_controller.rb
  controllers/settings/providers_controller.rb
  javascript/controllers/
    compound_calculator_controller.js
    savings_rate_chart_controller.js
    fire_variant_controller.js
    wealth_projection_chart_controller.js
  models/financial_planning/
    savings_rate.rb
    budget_analyzer.rb
    fire_progress.rb
    wealth_projector.rb
    holdings_cost_basis_series.rb
  models/income_statement.rb
  models/income_statement/investment_contributions_total.rb
  models/kite_item.rb (+ importer, provided, unlinking)
  models/kite_account.rb
  models/provider/kite_adapter.rb
  models/provider/kite/{holdings_sync,mutual_fund_sync}.rb
  models/provider/yahoo_finance.rb
  models/planning_setting.rb
  views/financial_planning/
    show.html.erb
    _savings_rate.html.erb
    _budget_analyzer.html.erb
    _bucket_picker.html.erb
    _fire_progress.html.erb
    _wealth_projector.html.erb
config/locales/views/financial_planning/en.yml
db/migrate/20261013000100_*.rb
db/migrate/20261013000200_*.rb
db/migrate/20261014000100_*.rb
lib/indian_number_formatter.rb
bin/deploy
.githooks/post-merge
PROJECT_DETAILS.md
wip/kite/ (deleted Syncer, SyncCompleteEvent; README explaining removal)

## 16. API Endpoints (financial planning)

- GET /financial_planning — show (HTML, preview-gated)
- GET /financial_planning/projection — JSON: years, balances, balance_labels, final_balance, final_balance_label, monthly_contribution, growth_rate_pct, currency
- PATCH /financial_planning/bucket — params: category_id, bucket
- PATCH /financial_planning/setting — params: planning_setting[fire_variant, fire_target_year, fire_withdrawal_rate_pct, annual_growth_rate_pct]

## 17. How To Run Tests

```bash
docker build -f Dockerfile.test -t sure-test:work .
docker start suretest-postgres suretest-redis
docker run --rm --network suretest -v "/path/to/repo:/rails" -w /rails \
  -e RAILS_ENV=test -e DB_HOST=suretest-postgres -e DB_PORT=5432 \
  -e POSTGRES_USER=postgres -e POSTGRES_PASSWORD=postgres -e POSTGRES_DB=sure_test \
  -e REDIS_URL=redis://suretest-redis:6379/0 \
  sure-test:work bin/rails test <path>
```

## 18. Deployment (bare metal LXC)

- No Docker (docker crashed 7x due to ENOMEM)
- Services: sure.service (puma), sure-worker.service (sidekiq), systemd
- ExecStartPre: /opt/sure/bin/rails db:prepare (runs migrations on restart)
- EnvironmentFile: /etc/sure/.env
- Update: git pull origin main (now a git clone), bin/deploy auto-runs
- Need EXCHANGE_RATE_PROVIDER=frankfurter or silent rate-1 conversion
- Need KITE_API_KEY, KITE_API_SECRET in env
- Zerodha redirect URL: https://desktop-nt9v6sa.taildc6d46.ts.net/kite/callback
- Tailscale serve on port 3000 (Windows side)

## 19. Key Gotchas — moved

The 41-item gotcha list that used to sit here was a verbatim duplicate of §22,
which holds every one of those items plus nine more. §22 is the only copy that
is maintained; edit that one.

## 21. What's Pending

This list is superseded by §23.4 (owner actions) and §23.6 (build order). Kept only
so the history of decisions is not lost. What used to be here that is now **DONE**:
deploy to the LXC, git-pull deployment, Zerodha redirect URL, preview features,
XIRR/tax research (unblocked — see §23.3), Yahoo Finance (works; quota is the
constraint, not hangs), price history (backfilling nightly), `EXCHANGE_RATE_PROVIDER`
and `SECURITIES_PROVIDER` documentation notes.

Still genuinely open and not covered by §23:

- Visual verification of savings split by user (needs preview_features toggle).
- `Family#balance_sheet` memoization quirk (noted, not fixed).
- Customisable 50/30/20 targets (only category assignment, not target %).
- No UI for `Security::Price` history (rows exist, nothing renders them).
- 5 pre-existing CRLF test failures (Windows only, pass on Linux).
- Delete `/opt/sure-pre-git` on the LXC (frees ~544 MB).
- `kite_accounts.current_balance` is never written (the balance anchor replaced it).

## 22. Key Gotchas (master list)

Deduplicated 2026-10-26. Grouped by area rather than numbered by the order they
were discovered. The 50-item list this replaces repeated several entries.

**Conventions and tenancy**

1. Always use `Current.user` and `Current.family`, never `current_user` or `current_family`.
2. Family tenancy: every query must be scoped to `Current.family`.
3. `Current.user` and `Current.family` are set by middleware, not by controller helpers.

**Money and numbers**

4. `BigDecimal` rides through `#to_json` as a string — coerce with `.to_f` in views.
5. `Float#to_s("F")` raises — use `BigDecimal`.
6. `positive_param` parses as `BigDecimal` for exactly that reason.
7. `ExchangeRate.rates_for` falls back to rate = 1 with a logged warning when no rate exists.
8. `IncomeStatement::ScopedTransactionsQuery` joins exchange rates on the exact date with `COALESCE(er.rate, 1)`.
9. Indian lakh/crore grouping is applied in `ApplicationHelper#format_money` through `delimiter_pattern:`; only the integer part is regrouped and `precision:` still applies (see H2.1).

**Family statements**

10. `Family#balance_sheet` memoizes per user and survives `reload` — use `Family.find` for a fresh instance.
11. `Family#income_statement` is NOT memoized, unlike `balance_sheet`.

**Providers and market data**

12. Kite tokens are day-scoped; a stuck pending `Sync` blocks `sync_later` forever.
13. Kite `/trades` returns **only the current day's** tradebook — there is no historical endpoint. Purchase dates must come from a Console tradebook CSV (§23.3).
14. `holdings.cost_basis` is **per share**, not per position (`Holding#avg_cost`). `investment_statement` and `calculate_trend` multiply by qty.
15. Yahoo Finance works; the constraint is quota, not hangs. Production sets `SECURITIES_PROVIDERS=yahoo_finance,mfapi`; the old advice not to enable it is obsolete.
16. AMFI's `NAVAll.txt` answers 302 and plain Faraday will not follow it — `AmfiSchemeIndex` follows one hop by hand and never caches an empty index.
17. `ImportMarketDataJob` runs daily, after both the NSE close and AMFI publication.
18. `Account::MarketDataImporter` syncs the exchange rates foreign-currency accounts need.
19. `Security::Price` stores price history but has no UI.
20. `Security::Provided#find_or_fetch_price` and `#import_provider_prices` exist; a security with no explicit provider infers one from `amfi_scheme_code`, else `country_code == "IN"`.
21. A Kite sync runs on the `integrations` queue, which must be declared in `config/sidekiq.yml` — otherwise its jobs sit in Redis forever (§H3.2).
22. `DebugLogEntry.capture(...)` for support-relevant failures, with provider and family context.

**Accounts, trades and valuation**

23. Provider-linked accounts are excluded from `Account.manual`; anything that lists "your accounts" must query accounts directly, not `manual`.
24. A linked account's balance is reverse-calculated from its latest anchor. With no anchor it materializes to 0.00 and disappears from net worth.
25. `Portfolio::Xirr` and `Portfolio::FlowClassifier` are written, tested and **not wired to any view**.
26. `Trade#qty` is signed (negative = sell) and `Trade#price` is per unit; a `Trade`'s date lives on its `entries` row, not on `trades`.
27. `security_splits` must be applied before comparing per-unit costs, or a split reads as a loss.

**Planning figures**

28. `PlanningSetting#bucket_for` prefers the family override, then `DEFAULT_BUCKETS`.
29. `PlanningSetting::RESET_BUCKET = "__default__"` is a sentinel, not a bucket name.
30. `SavingsRate#invested` = max(recorded transfers, holdings cost-basis delta), capped at income when income is positive.
31. `SavingsRate#expenses` = `total_expenses` minus recorded contributions; `#cash_savings` = income minus `total_expenses`; `#savings` = `cash_savings + invested`.
32. `SavingsRate#percent` = `cash_savings / income`, `#total_percent` = `savings / income`; both nil when income is nil.
33. `WealthProjector#growth_rate_pct` routes through `growth_rate`; `#projected_balance` guards against zero growth; `#balance_after_months` projects a given month offset.
34. `FireProgress`: Coast FIRE uses the target **year** (there is no birth date in the schema), and `#months_until_target_date` is nil once that year has passed.
35. `FireProgress#coast_on_track?` compares the projection at the target date against the target; `#projected_balance_at_target_date` uses `balance_after_months`.
36. `PlanningSetting#fire_variant` defaults to `"standard"`; `#coast_fire?` checks for `"coast"`.
37. `PlanningSetting::FIRE_VARIANTS` has five variants; withdrawal rates: lean 3.3, coast 4.0, barista 6.5, standard 4.0, fat 3.0.
38. `HoldingsCostBasisSeries` uses each account's own latest date and converts through `ExchangeRate.rates_for`.
39. `BudgetAnalyzer#bucketed_categories` lists all family categories with their effective bucket; `#to_donut_segments` turns that into donut segments.

**Frontend**

40. `toRate()` in `savings_rate_chart_controller.js` coerces BigDecimal strings to numbers; without it the chart renders NaN.
41. `render()` in `wealth_projection_chart_controller.js` merges new data and redraws, and is only reachable when the chart element sits **inside** the controller element — a Stimulus target must be a descendant.
42. Donut colours: `d3.color("var(--token)")` returns null, so `donut_chart_controller.js` passes colours as strings through `.style()` instead of `.attr("fill")`. A null reaching `.opacity` blanked the whole donut.

**Environment**

43. `db:prepare` stamps `schema_migrations` without running migrations on an empty database.
44. The reverse proxy at `finance.lan` caches aggressively — use cache-busting headers.

---

# H1. Session Handoff (2026-10-25) — graph fix done, INR formatting half-wired

Written so a new session (a different model provider) could resume without
re-investigating. **Historical: this work was committed and pushed on 2026-10-25**
(4eccb66d and earlier); the paragraph below said otherwise at the time.

## H1.1 What is finished and verified

**Graph did not respond to sliders — FIXED.**
Root cause: in `app/views/financial_planning/_wealth_projector.html.erb`, the chart
`<div>` sat *outside* the element carrying `data-controller="compound-calculator"`
(the controller's wrapper closed just before it). A Stimulus target must be a
descendant of its controller's element, so `data-compound-calculator-target="chart"`
never resolved and `render()` was never called. The chart is now nested inside that
wrapper. Two range inputs also gained `autocomplete="off"` and the file gained a
trailing newline to satisfy ERB lint.

**Float precision in growth-rate math — FIXED.**
- `app/models/planning_setting.rb` — `growth_rate` now `BigDecimal(...) / 100`
  instead of `to_f / 100`.
- `app/controllers/financial_planning_controller.rb` — `ratio_param` now `/ 100`
  instead of `/ 100.0`.
The projector itself already used `BigDecimal` throughout.

**Verified results (Docker, image code — no Windows bind mount):**
- `bin/rails test` on financial-planning suite: **104 runs, 279 assertions, 0 failures, 0 errors**
- `bin/brakeman --no-pager`: **0 warnings, 0 errors**
- `bundle exec erb_lint _wealth_projector.html.erb`: **no errors**
- `bin/rubocop` on changed Ruby files: **no offenses**

**Caveat on what that covers.** Those runs happened AFTER the ERB fix and the two
BigDecimal edits, so those three are genuinely verified. The `Family::NUMBER_FORMATS`
constant and validation were added *after* that test run and are therefore **NOT yet
tested**. The next session must run the suite before trusting them. Risk is low — every
existing family gets the column default `"western"`, so the new inclusion validation
should pass — but it is unverified, not verified.

**`AGENTS.md`** — added a "Communication style" section (owner is not a professional
programmer; explain in plain language, define jargon, keep answers short).

## H1.2 What is INCOMPLETE

`families.number_format` (values `"western"` | `"lakh_crore"`, default `"western"`,
DB check constraint already exists from `db/migrate/20261013000100_add_indian_market_support.rb`).
`lib/indian_number_formatter.rb` already implements `.format` and `.compact`.
Nothing was consuming either yet. Steps 1–2 below are DONE; 3–7 are NOT.

1. **DONE** `app/models/family.rb` — added `NUMBER_FORMATS = %w[western lakh_crore].freeze`
   and `validates :number_format, inclusion: { in: NUMBER_FORMATS }` (next to the
   existing `date_format` validation).

2. **DONE** `lib/indian_number_formatter.rb` — already existed; unchanged.

3. **TODO** `app/controllers/users_controller.rb:117` — add `:number_format` to
   `family_attrs`. This is the actual save path; `Settings::PreferencesController#update`
   only writes *user* preferences and is NOT where family settings land.

4. **TODO** `app/helpers/application_helper.rb:186` — `format_money` currently does
   `Money.new(number_or_money).format(options)`. Add Indian grouping when
   `Current.family&.number_format == "lakh_crore"`. Recommended low-risk approach:
   pass `delimiter_pattern: INDIAN_GROUPING` through to `number_to_currency` rather
   than bypassing `Money`, so existing `precision:`/`format:` options keep working.
   Pattern: `/(\d+?)(?=(\d\d)+(\d)(?!\d))/` → `1,23,45,67,890`.

5. **TODO** `app/views/settings/preferences/show.html.erb:15` — add a
   `family_form.select :number_format, Family::NUMBER_FORMATS ...` next to the existing
   `:date_format` select. Note the form uses `data: { controller: "auto-submit-form" }`.

6. **TODO** `config/locales/views/settings/en.yml:191` — add label keys beside the
   existing `date_format:` key. Other locales can fall back to English for now.

7. **TODO** `app/javascript/controllers/wealth_projection_chart_controller.js:352` —
   `_fmtMoneyShort` hardcodes K/M. Needs L/Cr when the family uses lakh_crore. Pass the
   setting in via a new `data-wealth-projection-chart-number-format-value`. Tooltips and
   the end-of-line label already use server-sent `balance_formatted`, so only axis ticks
   need JS work.

8. **TODO tests** — no `test/lib/indian_number_formatter_test.rb` exists. Add one, plus a
   `Family` validation test for an invalid `number_format`. Precedent: `test/lib/money_test.rb`.

## H1.3 Docker test recipe that actually works

The documented recipe in section 17 is **wrong for this machine** and `Dockerfile.test`
does not exist. Do NOT bind-mount the repo — Rails boot hangs indefinitely reading gems
over the Windows→Linux mount. Instead copy files into a container built from an existing
image.

Working image: `sure-dev-app:live` (Rails 8.1.3.1, gems at `/usr/local/bundle`).
Broken image: `sure-test:work` (empty/invalid gemspecs — do not use).
Containers: `suretest-postgres`, `suretest-redis`, network `suretest`.

```
docker start suretest-postgres suretest-redis
docker rm -f suretest-work
docker run -d --name suretest-work --network suretest --entrypoint /bin/bash \
  -e RAILS_ENV=test -e DB_HOST=suretest-postgres -e DB_PORT=5432 \
  -e POSTGRES_USER=postgres -e POSTGRES_PASSWORD=postgres -e POSTGRES_DB=sure_test \
  -e REDIS_URL=redis://suretest-redis:6379/0 sure-dev-app:live -lc "sleep infinity"
# copy ONLY changed files in, then:
docker exec suretest-work sh -lc "cd /rails && bin/rails test <path>"
```

Gotchas learned the hard way:
- **Exit code 1 is a false alarm.** A Minitest deprecation notice goes to stderr and
  PowerShell surfaces stderr as a failure. Read the summary line: `0 failures, 0 errors`
  means green. Do not chase the exit code.
- Never put PowerShell cmdlets (`Select-Object`, etc.) inside the container's `sh -lc`
  string — that produced `sh: Select-Object: not found`.
- The image has no `.git` and no `Gemfile.lock` mismatch; copy source files in, don't
  expect git commands inside.
- Docker Desktop must be running (`docker info`) or all commands fail with a npipe error.

## H1.4 Product decisions already made by the owner

- **Stocks:** use **daily closing prices** from Yahoo Finance (reliable without login).
  Not intraday. Zerodha remains the source for holdings and trades.
- **Mutual funds:** use **AMFI official daily NAV** (no login, no token expiry). Zerodha
  still supplies holdings/trades. Yahoo is unreliable for Indian MF NAVs.
- **INR display:** lakh/crore grouping is wanted; `1,00,00,000` for one crore.
- **Kite today:** pulls holdings once per valid daily session token; token is day-scoped,
  so price refresh stops after expiry. That is why it feels like a one-time pull.
- Later features (not started): XIRR wiring, tax harvesting, tax estimate. `Portfolio::Xirr`
  and `Portfolio::FlowClassifier` already exist but are not wired to views.

## H1.5 Next-session starting order

1. Finish steps 3–7 in 20.2 (INR formatting end to end).
2. Add tests from step 8.
3. Run the Docker recipe in 20.3 and confirm green.
4. Then begin the Yahoo/AMFI price pipeline — read
   `app/models/provider/yahoo_finance.rb`, `app/models/market_data_importer.rb`,
   `app/models/security/provided.rb`, and the Kite scheduler in
   `app/services/kite/sync_scheduler.rb`.
5. `bin/rails db:migrate` was NOT run. The `number_format` column already exists in the
   schema from migration `20261013000100`, so no migration is needed for this work.

---

# H2. Session Update (2026-10-25, later) — INR complete, price providers wired

## H2.1 Lakh/crore display: done and verified

Steps 3–8 of H1.2 are finished:

- `app/controllers/users_controller.rb` — `:number_format` added to `family_attrs`
  (this, not `Settings::PreferencesController`, is the real save path).
- `app/helpers/application_helper.rb` — `format_money` adds
  `delimiter_pattern: INDIAN_DELIMITER_PATTERN` when the family chose `lakh_crore`.
  The pattern rides through `Money#format` → `number_to_currency`, so `precision:`
  and locale symbol placement keep working, and only the integer part is grouped.
- `app/views/settings/preferences/show.html.erb` — Number format select. Uses
  `help_text:`, **not** `hint:` (the form builder ignores `hint:`).
- `config/locales/views/settings/en.yml` — `number_format`, `number_format_hint`,
  `number_formats.{western,lakh_crore}`.
- `app/javascript/controllers/wealth_projection_chart_controller.js` — new
  `numberFormat` Stimulus value; `_fmtMoneyShort` emits `L`/`Cr` for lakh_crore.
  Only axis ticks need JS; tooltips use server-sent `balance_formatted`.

`1,00,00,000` renders as one crore as requested.

## H2.2 Two pre-existing `IndianNumberFormatter` bugs — fixed

The module existed but nothing consumed it, which is why its bugs went unnoticed:

1. Whole-number amounts dropped their decimals — `format(1234567)` gave
   `"12,34,567"` instead of `"12,34,567.00"`, because `Integer#to_s` has no `"."`
   to split on.
2. `compact` **always raised** `ArgumentError`: its bare `format('%.2f', value)`
   resolved to this module's own `format` method, not `Kernel#format`.

Both fixed, with `test/lib/indian_number_formatter_test.rb` covering them.

## H2.3 Daily price pipeline: providers wired (the actual blocker)

The pipeline was mostly built already — `Provider::YahooFinance` (daily closes,
`.NS`/`.BO` for XNSE/XBOM), `Provider::Mfapi` (official AMFI NAV),
`MarketDataImporter`, and `ImportMarketDataJob` on a `0 22 * * 1-5` UTC cron
(03:30 IST the next morning — after both NSE close and AMFI publication).

**The gap was that securities carried no `price_provider`.** Both Kite syncs
created securities without one, so `price_data_provider` fell back to "first
enabled provider" — and an AMFI scheme code is not a ticker, so a stock provider
returned nothing and mutual fund NAVs never updated.

- `app/models/provider/kite/holdings_sync.rb` — new equities get `yahoo_finance`.
- `app/models/provider/kite/mutual_fund_sync.rb` — new funds get `mfapi`.
- `app/models/security/provided.rb` — new `inferred_price_provider`
  (`amfi_scheme_code` → mfapi, else `country_code == "IN"` → yahoo_finance).
  This repairs **already-imported** securities with no backfill or migration.

Verified live from the container: mfapi returned real INR NAVs for scheme
`125497`; Yahoo returned INR daily closes for `RELIANCE.NS`. **The old "Yahoo
hangs" problem does not reproduce** with the current 5s timeout / 2 retries.

### Still required in production (config, not code)

`Setting.enabled_securities_providers` falls back to the singular
`SECURITIES_PROVIDER` when the plural is unset, so only one provider can be
active at a time. On the LXC, in `/etc/sure/.env`:

```
SECURITIES_PROVIDERS=yahoo_finance,mfapi
```

Then restart both services. Without this the inferred provider resolves to nil
and silently falls back to the old behaviour.

## H2.4 Full test suite — actually run

`bin/rails test` on a faithful copy of the working tree inside `sure-dev-app:live`:
**11,706 runs, 53,670 assertions, 6 failures, 2 errors, 34 skips.**

All 8 are the known environment artifacts, none caused by this work:
- 3 `AccountStatementTest` + 2 `Pdf::TextExtractorTest` — PDF fixtures corrupted
  by CRLF (`.gitattributes` does not cover `*.pdf`).
- 1 `Provider::FamilyGeneratorTest` and 1 `RecurringTransaction::PipelineTest` —
  they regex-match `\n` but Windows-sourced files carry `\r\n`.
- 1 `SnaptradeAccount::ActivitiesProcessorTest` — float precision.

These pass on the Linux LXC except the PDF ones.

## H2.5 Preview gotchas worth remembering

The `sure-dev-app` container bakes its code into the image (no bind mount). To
preview local changes you must `docker cp` the changed files in **and**
`bin/rails tailwindcss:build`, otherwise Tailwind classes written for new markup
are absent from the compiled CSS. Clear `/rails/tmp/pids/server.pid` before
restarting or Puma refuses to boot. The app registers a service worker, so a hard
refresh (or unregistering it) is needed to see new JS.

Running the full suite needs a **faithful** tree: a partial `docker cp` of only
changed files makes unrelated tests fail (e.g. `YahooFinance` retry defaults,
`max_retries`) because stale test files stay behind. Copy `app config lib test db
spec bin` wholesale, not just the diff.

---

# H3. Production Bring-Up (2026-10-26) — Zerodha working end to end

Zerodha had **never** worked on the LXC. The connection had only ever been made
against the local Docker demo, and six separate faults were hiding behind that.

## H3.1 Why the Kite login went nowhere

The registered Kite Connect redirect URL is
`https://desktop-nt9v6sa.taildc6d46.ts.net/kite/callback`, served by **Tailscale
serve on the Windows PC** — and it proxied to `127.0.0.1:3000`, which is Docker
Desktop's port mapping, i.e. the demo container. Every login landed in the demo
database; production never saw a callback.

Tailscale cannot proxy to `192.168.1.100` directly (502): that host is only
reachable *through* the tailnet, so its own proxy loops. The working chain is:

```
Zerodha -> https://desktop-nt9v6sa.../  (tailscale serve)
         -> http://127.0.0.1:3100       (ssh -N -L 3100:127.0.0.1:3000 root@192.168.1.100)
         -> LXC puma :3000
```

`tailscale serve --bg http://127.0.0.1:3100` and the ssh tunnel must both be
running; a reboot drops them. Permanent fix: install Tailscale on the LXC and
serve there instead.

Kite requires an **HTTPS** redirect URL, so the plain-HTTP `finance.lan` path can
never be the callback. `RAILS_ASSUME_SSL` stays **false** — Rails already honours
Tailscale's `X-Forwarded-Proto: https` (verified: `scheme: "https"` in the log),
and setting it true would break `finance.lan`, which is HTTP.

## H3.2 The six bugs

1. **`integrations` queue missing from `config/sidekiq.yml`.** All three Kite
   jobs declare `queue_as :integrations`; no worker polled it, so every
   `Kite::SyncPortfolioJob` sat in Redis forever. The cron jobs looked healthy
   only because `Kite::SyncScheduler` pins them to `scheduled`.
2. **No Kite section on the accounts page.** `Account.manual` is
   `where(account_providers: { id: nil })`, so provider-linked accounts are
   excluded; the index renders one section per provider and Kite had none. Added
   `kite_items/_kite_item.html.erb` plus `@kite_item` in the controller.
3. **Cost basis multiplied by quantity.** `holdings.cost_basis` is **per share**
   (`Holding#avg_cost` returns it verbatim; `calculate_avg_cost` divides total
   cost by total qty). Both Kite syncs stored `average_price * qty`, inflating
   cost by the position size — a 584-unit fund reported a ₹2.87 crore loss
   (−99.8%) and, because `investment_statement` multiplies qty by avg_cost again,
   a portfolio denominator in the crores that pushed every weight to 1.0%.
4. **No balance anchor.** Kite reports holdings, not deposits, so
   `Balance::ReverseCalculator` had no total to work back from and derived cash
   as the negative of the holdings. Zero net, so ₹1.67 lakh stayed out of net
   worth. `Provider::Kite::BalanceSync` anchors each account to latest holdings +
   `/user/margins` cash, **before** the account syncs.
5. **Funds identified by ISIN.** Zerodha's `/mf/holdings` gives `tradingsymbol`
   as an ISIN (`INF959L01FX6`); mfapi is keyed by scheme code (`149892`) and
   answers 400 to an ISIN. `AmfiSchemeIndex` maps ISIN -> scheme code from AMFI's
   official `NAVAll.txt` (both identifiers on one row, either ISIN column
   resolves). `MutualFundSync` now stores the scheme code as the ticker and keeps
   the ISIN, correcting ISIN-keyed funds **in place** (matched by ISIN) so no
   duplicate security is created.
6. **Rights entitlements priced forever.** `OLAELEC-RE-BE` is a renounceable
   entitlement, not tradable; Yahoo 404s it on every fetch. `HoldingsSync` marks
   such symbols offline with a reason.

## H3.3 Things that will bite next time

- **AMFI's URL answers 302**, and plain `Faraday.get` does not follow it — the
  body is a 169-byte redirect page that parses to zero ISINs. `AmfiSchemeIndex`
  follows one hop by hand. It also refuses to cache an empty result, so one bad
  fetch does not cost a day of fund pricing.
- **Yahoo's quota is brutal from this IP.** A 24-month backfill of 19 securities
  fails after two or three requests *at any spacing*, so `backfill_price_history`
  (cron `30 19 * * *`) tops up three securities a night, shallowest series first,
  and finishes in about a week.
- `kite_accounts.current_balance` is **never** populated: `upsert_from_kite!`
  exists but nothing calls it. Balance comes from the anchor instead.
- For the monthly-sync workflow (owner resyncs Zerodha monthly, not daily):
  holdings and cost basis refresh at sync time; **prices still update daily**
  from Yahoo/mfapi, so valuations stay current without a Kite login. The daily
  "session expired / reconnect" prompt is expected noise, not a fault.

## H3.4 Verified state at end of that session

- Holdings 19, portfolio ₹1,67,286.76; both accounts anchored and matching.
- `/accounts` returns 302 (login) with no errors; Zerodha section renders.
- 9 securities hold ≥1 year of daily prices; 6,599 price rows, earliest
  2024-10-26. The 3 funds each have 731 NAV points.
- Tests: `test/models/amfi_scheme_index_test.rb`, `test/jobs/
  market_data_history_backfill_job_test.rb`, `test/models/provider/kite/*`, and
  `test/controllers/accounts_controller_test.rb` cover every fix above.

---

# 24. Performance pass (2026-11-05)

## 24.1 Where it stood

Development server on this VM, demo data (8,404 entries, 30 accounts), measured with
`curl` after login (warm server, no other load):

| Page | Time | SQL queries (logged) |
| --- | --- | --- |
| Financial planning | 2.17 s | 692 |
| Dashboard | 0.82 s | 138 |
| Accounts | 0.38 s | 82 |
| Reports | 1.16 s | 354 |

Rails process: ~615 MB RSS. `log/development.log` had reached 38 MB in a session
because every SQL statement was logged with its caller trace.

## 24.2 What changed

- **Shared collaborators per request.** The planning controller now builds one
  income statement, balance sheet, investment statement, tax-lot engine and set of
  prepared goals, and passes them into the cards. Each of those objects memoises its
  own aggregates, so the page stopped re-running the same twelve-month expense,
  balance and contribution queries for every card (savings rate, emergency fund,
  debt, FIRE, health score, cash flow, coaching, stress test, allocation, fees, tax
  harvesting). Constructors keep working without the injected collaborators, which
  is why the existing tests needed no changes.
- **Development caching enabled** (`bin/rails dev:cache`; memory store + compiled
  template caching). The app's income-statement queries are already written to be
  cached and invalidated by `family.entries_cache_version`, so repeat loads became
  cheap without serving stale figures when data changes.
- **Cheaper development logging**: log level is `:info` (overridable with
  `RAILS_LOG_LEVEL`), verbose SQL caller traces are off (overridable with
  `RAILS_VERBOSE_SQL=true`). Request logs and errors remain.
- Deleted the rotated 101 MB test log.

## 24.3 Numbers after

| Page | Before | After (warm) |
| --- | --- | --- |
| Financial planning | 2.17 s | ~1.05–1.15 s |
| Dashboard | 0.82 s | ~0.60–0.65 s |
| Accounts | 0.38 s | ~0.30–0.33 s |
| Reports | 1.16 s | ~0.70–0.75 s |
| Transactions | 0.80 s | ~0.55 s |

Planning page cold start (first request after a server restart, empty cache) is
~2.2 s; every load after that is roughly half the old time. Rails RSS is ~700 MB
with the in-process cache (the cache costs memory to save CPU).

## 24.4 Trade-offs and how to toggle

- `bin/rails dev:cache` toggles development caching. Off = lower memory, slower
  repeat loads; on = faster, ~100 MB more RAM. The demo server currently has it on.
- Restarting the server empties the memory cache, so the first planning load after
  a restart is the slow one.
- To trace queries again: start the server with `RAILS_LOG_LEVEL=debug` and
  `RAILS_VERBOSE_SQL=true`.

## 24.6 Second optimisation pass (resource-focused)

- **Diagnostics cached.** `DataConfidence` and `TaxReadiness` now cache their
  checks for two minutes, keyed by the family's entry/account versions, the latest
  security and exchange-rate change, the date and the user. Both are diagnostic
  panels rather than ledger figures, so a couple of minutes of staleness while
  someone edits a transaction is acceptable, and a real change busts the key.
- **No duplicate scans.** `TaxReadiness` receives the page's `DataConfidence`
  instance instead of building a second one, so holdings and price scans run once.
- **Memory is capped**, not unbounded: the development cache store is limited to
  64 MB. A development server can no longer grow its cache indefinitely.
- **Test logs quietened.** The test environment logs at `:warn` (restore with
  `TEST_LOG_LEVEL=debug`), which took a suite run's log from about 100 MB to under
  1 MB. The rotated test log was deleted.
- **Cache pre-warm on boot.** The development launcher warms the planning page
  once the server accepts requests, so the first visit after a restart no longer
  pays the cold-cache cost: 2.2 s before, about 1.1 s now.
- **Repeatable benchmark.** `bin/benchmark_planning` logs in with the demo user
  and prints per-page times, so any future change can be compared against these
  numbers. Run it against an idle server.

Current state with the demo dataset (idle server, warm cache):

| Page | Baseline | Now |
| --- | --- | --- |
| Financial planning | 2.17 s | ~1.07–1.11 s |
| Dashboard | 0.82 s | ~0.63–0.69 s |
| Accounts | 0.38 s | ~0.29–0.33 s |
| Reports | 1.16 s | ~0.75–0.80 s |
| Transactions | 0.80 s | ~0.55–0.65 s |

Rails process: ~700 MB RSS (cache capped at 64 MB; baseline was ~615 MB without
caching — the extra memory is the price of the faster pages). Development and test
log directories stay under 1 MB per suite run. All five pages return 200.

## 24.5 Validation

Full suite: 14,721 runs, 93,979 assertions, 0 failures, 0 errors (38 upstream
skips). RuboCop on the changed files: no offenses.

# 23. Current State and the Indian Tax Phase (2026-10-26)

Written for whoever picks this up next, human or model. Everything in §23.1 and §23.2
was **verified against the running LXC**, not inferred from code. Everything in §23.4
is a plan, and §23.4 says which of it must be re-checked before it is trusted.

## 23.1 Shipped, pushed and deployed

Eight commits, `main` in sync with `origin`:

| Commit | What it did |
| --- | --- |
| `74a8048b0` | Added the `integrations` Sidekiq queue — Zerodha syncs had been sitting in Redis unprocessed forever |
| `bc1fd6494` | Zerodha-linked accounts now appear on `/accounts` (provider accounts are excluded from `Account.manual`) |
| `e73494a2d` | Cost basis is per share, not per position; account balances anchored from holdings |
| `ab3213ead` | Kite mutual funds priced by resolving ISIN to an AMFI scheme code |
| `38c907e5d` | AMFI 302 redirect followed by hand; empty index is never cached |
| `bf06a69c2` | `market_data:backfill_prices[24]` rake task fills price history |
| `a679ece0d` | `MarketDataHistoryBackfillJob` tops up 3 securities a night at 01:00 IST |
| `b4eccb66d` | This document |

Verified live afterwards: 19 holdings, portfolio **₹1,67,286.76**; Zerodha Equity
₹63,895.48 and Zerodha Coin ₹1,03,391.28 both anchored; security weights 31.45%,
22.06%, 15.02% (they were ~1% each when cost basis was wrong); returns +7.36%,
+2.51%, +11.53%, −38.51%; 3 funds carry AMFI codes 122639 / 149892 / 150892 with 731
NAV rows each; `OLAELEC-RE-BE` (a rights entitlement) marked `offline` instead of
404ing Yahoo nightly.

## 23.2 What is collecting data while we wait

Nothing needs to be clicked except one monthly Zerodha login.

- `ImportMarketDataJob` — `0 22 * * 1-5` UTC (03:30 IST) — daily closes from Yahoo for
  equities, official AMFI NAV for funds. **Prices keep updating even when the Kite
  session has expired**; holdings refresh only when the login happens.
- `MarketDataHistoryBackfillJob` — `30 19 * * *` (01:00 IST) — 3 securities a night.
  It exists because Yahoo throttles after two or three requests from this IP *at any
  spacing*; a single 19-security backfill cannot succeed.

State at hand-off: **6,599 price rows**, earliest 2024-10-26, **9 of 18** securities
with a year or more. About a week of nights finishes the rest.

**Gate for starting tax work:** enough history to compare a sale against its purchase
date. Check with:

```ruby
Security.joins(:prices).group("securities.id").having("count(*) > 200").count.size
```

At 16+ of 19, the data is good enough for a first capital-gains pass over the current
financial year.

## 23.3 The real blocker for tax: we have no purchase dates

This is the one finding that changes the plan, so it is written out in full.

- A `holdings` row has a `date`, but that is the **valuation snapshot** date, not the
  day anything was bought. There is no purchase date and no lot structure anywhere in
  the schema.
- Lots can only come from `trades`. A `Trade` has `security_id`, signed `qty`, per-unit
  `price` and `fee`; its **date and account live on `entries`** (`entries.date`,
  `entries.account_id`) because `Trade` is `Entryable`. That join is the whole lot
  source.
- `Provider::Kite::TradeImporter` calls Kite's `/trades`, which returns **only the
  current trading day's** tradebook. Kite Connect has no historical tradebook endpoint.
  So matching the owner's monthly resync pace, most trades will never be seen.
- Therefore, for everything already held: **purchase dates are unobtainable from the
  API.** They exist in Zerodha Console → Reports → *Tradebook* (CSV, any date range),
  and Console's *Capital gains statement* for a financial year is the ground truth to
  reconcile against.

Consequence for the build: the tax feature needs a **one-time CSV import** of the
Console tradebook, then forward capture of `/trades` while a session is live. Without
the import, the feature can only describe gains made on positions bought after the
import date.

Second consequence, subtler: the existing `Trade#realized_gain_loss` uses the
**average cost of the latest holding on or before the sale date** and returns a
`Trend`. That is a reasonable portfolio figure and it is *wrong for tax*, because
average cost erases which shares were sold, and lot age is exactly what decides
12 months (long-term) versus 11 months (short-term). Tax needs FIFO lots.

## 23.4 The rules to encode — RE-CHECK BEFORE SHIPPING ANY FIGURE

Last confirmed against the **Finance (No. 2) Act 2024**, which applies to gains
realised **on or after 23 July 2024**. A web search was unavailable while writing
this, so no rate below has been verified against a 2025/26 Finance Act. Treat this
as the shape of the problem, not as the answer:

- **Listed equity shares and equity-oriented mutual funds (STT paid):** held ≤12
  months → short-term, 20% (s.111A). Held >12 months → long-term, 12.5% (s.112A),
  with the first **₹1.25 lakh of long-term gains per person per financial year
  exempt**. No indexation.
- **Debt / "specified" mutual funds bought on or after 1 April 2023:** gains are taxed
  at the person's **slab rate** whenever sold. No long-term rate at all. This is why
  a fund needs its category recorded, not just a ticker.
- **Unlisted shares and foreign shares** (the US stocks in the IBKR account): the
  long-term threshold is **24 months**; long-term rate 12.5%; short-term at slab.
- **Set-off (s.74):** a short-term loss offsets short-term gains first, then long-term
  gains; a long-term loss offsets **only** long-term gains. Unused losses carry
  forward **8 assessment years, but only if that year's return was filed on time**.
- **Cess and surcharge:** 4% health & education cess on the tax; surcharge applies
  above income thresholds with a **15% cap** on s.111A/112A gains.
- **Grandfathering:** listed equity bought before 31 January 2018 may use the higher
  of actual cost and the 31 January 2018 fair market value. Let the user type it in.
- **India has no wash-sale rule.** Selling to book a loss and buying the same stock
  back the next day is allowed, which is what makes tax-loss harvesting legitimate
  here (in the US it is not).
- **Dividends are slab income**, not capital gains. They are `Transaction` rows, not
  trades — do not add them to proceeds.

## 23.5 Design decisions for the tax feature

- **Per person, not per family.** Tax is assessed per PAN. `accounts.owner_id` already
  exists. Family tenancy is a convenient view; it must never be the tax unit, and
  household totals must not be presented as one taxable person.
- **FIFO lots, never average cost.** One defensible method, stated on screen.
- **Never compute tax from `holdings`.** Holdings are for valuation. Lots come from
  trades only.
- **Currency.** Foreign holdings need INR: sale value at the sale date's rate, cost at
  the purchase date's rate. `ExchangeRate` rows for those dates already exist.
  Follow `Trade#converted_to_basis_currency`, which looks up the exact date and
  returns `nil` rather than pretending a missing rate is 1.0.
- **Estimate, do not file.** No ITR generation, no e-filing. The output is a number
  the owner can sanity-check and a schedule to hand to a CA. Say "estimate" on screen.
- **We do not know the owner's slab.** Either add an "other income this year" input,
  or show slab-taxed gains at 0% and label them plainly as not included.

## 23.6 Build order for the next session

1. **Confirm the data gate** (§23.2). Prices first; a capital gains number built on
   missing prices is a wrong number.
2. **Wire `Portfolio::Xirr`.** It is finished, tested and unused: Newton-Raphson with a
   bisection fallback, `rate_or_nil` for render paths, `ambiguous?` for series with
   several roots — the caller is told to hedge rather than present one root as *the*
   answer. Flows come from `Portfolio::FlowClassifier` (also finished, with a SQL and
   a Ruby form proved to agree). This is the cheapest win and needs no purchase dates.
3. **Lot engine** — a PORO, e.g. `Portfolio::TaxLots`, FIFO over trades, yielding
   `{security, acquired_on, qty, cost_per_unit, currency}`. Pure function, heavily
   tested; no migration.
4. **Zerodha Console tradebook CSV importer.** Turns the existing portfolio into
   taxable data. This is the step that unblocks real gains.
5. **`FinancialPlanning::CapitalGains`** — per financial year, per owner:
   short-term / long-term / slab buckets, ₹1.25 lakh exemption applied, set-off
   applied, cess and surcharge shown separately.
6. **Estimator view** — "if you sold everything today", per bucket and per person.
7. **Harvesting view** — losses available to book, ranked by which gains they would
   offset, with the buy-back caveat (no wash-sale rule, so the trade is real and has
   costs).

## 23.7 Things that will bite during the tax work

- `security_splits` exists and is populated for some securities. Apply splits and
  bonuses before computing per-unit cost, or a 1:10 split reads as a 90% loss.
- Rights entitlements (`-RE`, `-RE-BE`) are already marked `offline` by the Kite
  holdings sync. They have no cost until renounced or exercised — exclude from lots.
- `Trade#qty` is **signed** (negative = sell) and `Trade#price` is **per unit**.
  Proceeds = `price × qty.abs − fee`. A `cost_basis` read as a total instead of
  per-share is exactly the bug that produced a fake −₹2.87 crore in §22 — do not
  repeat it in the tax code.
- Broker cost basis may be corporate-action adjusted; the Console capital gains
  statement is the figure to reconcile against, and a mismatch must be shown to the
  user rather than silently hidden.
- Foreign shares also need **Schedule FA** disclosure in the ITR. That is a
  compliance checkbox, not a tax amount, but the cost of missing it is a penalty —
  worth surfacing in the UI even though we compute nothing for it.

## 23.8 Owner actions still outstanding

- **Rotate the Kite API secret and the Postgres password.** The repository is public
  and both appear in its git history (the file was redacted in `96f19c33a`; earlier
  commits still contain them).
- **Install Tailscale on the LXC.** The Kite callback currently depends on a tunnel
  started on the Windows PC; a reboot breaks the daily price sync's UI access and
  makes the callback return 502.
- **Log in to Zerodha once a month** (the agreed pace — monthly resync). The daily
  "session expired / reconnect" prompt is expected noise, not a fault.
- **Download the Console tradebook CSV once** so step 4 above has something to import.

# 25. Bug-fix pass before production (2026-11-06)

A focused hunt through the planning module found seven real bugs, each fixed with a
regression test. All were verified on the running demo and the full suite.

1. **"Remove" on a household member submitted the wrong form.** The delete
   `button_to` was nested inside the edit `form_with`; browsers ignore a nested
   `<form>` start tag, so the button posted the edit form instead of deleting.
   The delete form now sits outside the edit form, and a page-level test scans the
   rendered HTML for any nested `<form>` tags.
2. **Excluded trades were counted as tax data.** The tax-readiness trade count and
   the data-confidence purchase-date check did not filter `excluded: false`, so a
   transaction the user had deliberately excluded still counted as a recorded
   trade. Both now join through non-excluded entries only, with tests.
3. **Planning cards leaked unshared accounts.** Data confidence, tax readiness,
   realised gains, tax harvesting, capital-gains estimates, the fee audit and the
   Console tradebook importer used the family-wide `accounts.visible` scope instead
   of `accessible_by(user)`. In a family where accounts are shared selectively, a
   member could see another member's unshared trades, fees and tax figures — and
   could import a tradebook into an unshared account by guessing its id. All of
   them are now scoped the same way `/accounts` is, with privacy regression tests.
4. **Cross-family household links.** Insurance policies and estate items accepted
   a `household_member_id` from another family through crafted params. Both models
   now validate that the member belongs to the family.
5. **The tax profile could not be cleared.** Clearing the regime select submitted
   `""`, which failed the inclusion check; clearing a deduction submitted `nil`,
   which failed numericality. Both are normalised to "unset" before validation.
6. **Zero-growth projections had no ETA.** `months_to_target` divided through the
   growth-rate rearrangement and returned nil at 0% growth even though monthly
   contributions alone reach the target. The linear case is now handled and tested.
7. **A non-file tradebook param raised.** A crafted POST with a string instead of
   an upload reached `.read`; it is now treated as a missing upload, with a test.

Verification for this pass: full suite green (see commit), RuboCop, ERB lint,
Brakeman and Biome clean; `zeitwerk:check` passes in production mode; the Tailwind
build includes every class used by the new cards; `RAILS_ENV=production` asset
precompile completes; and the running demo returns 200 for the dashboard, planning
page, review page, accounts and reports.

# 26. Transactions list performance (2026-11-06)

The transaction list was slow on a production-sized ledger, and scrolling it felt
laggy. Two separate causes: a query whose cost grew with the whole ledger on every
page, and a page heavy enough that browsers had to lay out and paint every row.

## 26.1 What was measured

On the demo database plus 30,000 synthetic transactions (38,404 entries total):

| Request | Before | After |
| --- | --- | --- |
| /transactions page 1 (50 rows) | ~1.64-1.82 s | ~0.73-1.00 s |
| /transactions page 2 warm | ~1.76 s | ~0.77 s |
| SQL time on one page | ~1.09 s | ~83 ms |

Profiling each controller component showed the transfer-hint badge query
(`transaction_ids_with_transfer_candidates`) taking **958 ms** on a single page:
it started from every unmatched transaction in the family and joined outward, so
its cost was the size of the ledger, not the size of the page. The list query
itself was ~120 ms; the summary totals are already cached per filter/family.

## 26.2 Fixes

- **Page-driven transfer-hint query.** Hints now start from a CTE of the page's
  transaction ids and probe the existing `(currency, amount, date, account)`
  index for each row. All hint semantics are preserved (same 2-day window, 3%
  FX tolerance, rejected/matched pairs excluded, both accounts active, category
  and writable-account filters) — the 57 transfer-matching model tests and 131
  transactions/transfer controller tests pass unchanged. 958 ms → ~70 ms at
  38k entries.
- **Composite index `entries(entryable_type, entryable_id)`,** created
  concurrently in migration `20261106130000`, so looking up a page of entries by
  polymorphic id does not scan the whole table on a large production ledger.
- **Scroll smoothness:** transaction rows now set
  `content-visibility: auto; contain-intrinsic-size: auto 84px;`. The browser
  skips layout and paint for rows outside the viewport, which is the standard fix
  for a long list that paints slowly; rows are measured as they approach the view
  so the scrollbar stays stable.

## 26.3 Deploying

`bin/rails db:migrate` adds the index concurrently (safe on a live table; no
data rewrite), then restart the app. No data migration or configuration change.

## 26.4 Verification

Full suite: 14,736 runs, 94,016 assertions, 0 failures, 0 errors. RuboCop,
ERB lint, Brakeman and Biome clean. The demo returns 200 for the dashboard,
planning page, accounts and transactions after the change.

# 27. Transactions scroll jank: closed popovers were listening to every scroll (2026-11-06)

The remaining "Page Up / Page Down is laggy, and the lag grows with rows per page"
was front-end, not SQL. Every DS popover and DS menu called floating-ui's
`autoUpdate` in `connect()`, even while closed. The transactions list mounts a
popover for each row's category, tags and actions (plus tooltips): 359 popovers for
100 rows. Each `autoUpdate` installs scroll/resize observers, so one scroll of the
transactions pane triggered hundreds of callbacks and layout reads.

Measured in Chromium with a requestAnimationFrame recorder while sending three
PageDown presses on 100 rows (359 popovers):

| | max frame gap | frames > 50 ms |
| --- | --- | --- |
| Before | 83 ms | 2 |
| After | 17 ms | 0 |

17 ms is the same result as manually stopping every `autoUpdate` before the scroll,
so the observers were the entire jank. With 20 rows the effect was smaller, which
matches "lag is less with 20 rows".

## Fix

- `DS--popover`: start `autoUpdate` only when a panel opens; stop it when the panel
  closes (outside click, Escape, second click, Cancel). A panel that connects open
  still starts immediately.
- `DS--menu`: same lifecycle change for action menus.
- Category picker, tag picker and the user menu were re-tested opening and closing
  in the browser after the change; no page errors.

The previous content-visibility experiment is not needed for this. It stays
removed (commit 310dfbde4) because fixed-position popover panels are descendants
of the row and paint containment is a cross-browser risk.

## Deploy note

This is a JavaScript change: rebuild precompiled assets (normal Docker rebuild or
`bin/rails assets:precompile`) and restart, then hard-refresh the browser once.
No migration, no database change. Rows per page can be raised again (100 is smooth
in testing) without the old scaling penalty.

# 28. Savings Rate: spending in the Savings bucket counts as investing (2026-11-06)

The Savings Rate card only recognised investments from a recorded
`investment_contribution` transfer or a synced broker holdings change. A household
that records a monthly SIP or broker payment as an ordinary transaction, in a
category it treats as savings, saw it counted as spending and `invested` stayed at
zero -- the card said "no investments" while ₹10k a month was actually being put
away.

The card now uses the household's own 50/30/20 mapping: any spending in a
category assigned to the **Savings bucket** (by default "Savings & Investments"
and "Other Investments"; a family can override any category from the Budget card)
is counted as invested and removed from consumption. It appears in the invested
line, the "Saved incl. investments" figure and the dashed chart line, for both
this month and year to date.

Implementation notes:

- The measure is the Savings bucket total from `FinancialPlanning::BudgetAnalyzer`,
  so it uses the same category mapping as the budget card and cannot disagree
  with it.
- `invested` is the larger of three measures: recorded contribution transfers,
  Savings-bucket spending, and holdings cost-basis change. They are not summed,
  because the same purchase can be recorded more than one way.
- Only the holdings measure is capped at period income (its first-sync artifact
  guard). Real transfers and categorised investments are reported in full, even
  in a month where investment exceeds recorded income.
- `expenses` on the rate subtracts the larger of contribution transfers and
  Savings-bucket spending, so the annual review's expense figure does not charge
  investing as consumption either.

Tests: savings-bucket spending is invested and not spending (with a bucket
override), investing above income is still reported, and the existing
contribution/holdings/cap tests remain green.

# 29. Wealth page: dashboard-style widget hiding and the rename (2026-11-06)

The planning page is now labelled **Wealth** in the navigation and breadcrumbs
(and its heading), matching the label used before. The route and module names stay
`financial_planning` so no links or data change.

It also has the dashboard's edit mode:

- An **Edit widgets** button in the header switches to customise mode; **Done**
  leaves it.
- Every card gets the same eye control the dashboard uses; clicking it hides that
  card for the current user and redirects back to customise mode.
- A **Hidden widgets** card lists what is hidden and restores each with a
  plus button. The empty state reads "Every widget is shown. Hide one with its
  eye button.", matching the dashboard.
- If everything is hidden outside customise mode, an empty state offers Edit
  widgets rather than a blank page.
- Preferences are stored per user under
  `financial_planning_hidden_sections` in the existing user preferences JSON, so
  no migration is needed.
- Cards are rendered through a small wrapper partial (`financial_planning/_section`)
  keyed by a fixed server-side section map; the 23 card partials are unchanged.
- Paired rows collapse cleanly: if one of two cards is hidden the remaining card
  spans the row instead of leaving a hole.

Tests: customise mode shows controls, hide removes the card and shows the restore
button, restore brings it back, and the Wealth label is asserted. The hide/show
flow was also exercised in a real Chromium session (hide Investment charges, see
the hidden-widgets card, restore it).

Deploy note: ERB/locale-only change (plus Ruby for the preference method and
route); restart the app, no migration or asset rebuild.

# 30. Wealth page: drag-to-reorder widgets (2026-11-06)

The Wealth page now uses the dashboard's reordering model. Every card is a
sortable item in one responsive grid, with the same grab handle, keyboard
reordering (focus a card, Enter/Space to grab, arrow keys to move, Enter to
drop), touch press-and-hold, and per-user persistence.

- The order is saved as `financial_planning_section_order` in the user
  preferences JSON by PATCH /financial_planning/preferences (JSON, called by the
  sortable-list controller). No migration.
- The controller accepts only known section keys and keeps hidden cards' old
  slots after the visible ones, so hiding a widget and reordering the rest does
  not permanently move the hidden one.
- The page is now one grid rather than hard-coded rows. Widths are a fixed
  presentation default (`PLANNING_FULL_WIDTH_SECTIONS`): the broad cards — health,
  household, protection, estate, allocation, charges, realised/capital gains,
  harvesting, tax profile, budget, projection and stress test — span both
  columns; the rest sit two-up. The order is free across widths.
- The period picker sits above the grid (it only drives the budget analyzer).
- The saved order is merged with new sections on render: a newly shipped card
  appears after the saved ones instead of being hidden by an old preference.

Verified in Chromium: keyboard reordering moved the first card, persisted across
a reload, and no page errors occurred. Controller tests cover saving/rendering a
custom order and rejecting a non-list payload.

# 31. Automatic Indian bank transactions from bank alerts (2026-11-28)

Indian banks do not expose a public transaction API to individuals, and the RBI
Account Aggregator route needs an FIU licence, so the app imports what every bank
already sends: the transaction alert. Two channels feed one importer:

- **Email (IMAP).** A family saves an IMAP mailbox (Gmail app password or any
  provider) and the app polls unseen messages every ten minutes
  (BankAlertMailboxSyncJob, a config/schedule.yml cron entry). Point it at a
  Gmail label that a filter fills with bank alerts, so the inbox is not read.
- **Phone relay.** A token URL (POST /bank_alerts/:token) accepts a forwarded
  bank SMS from an Android SMS-to-URL app. The token only appends alerts; it is
  not an API key and cannot read or change the ledger.

Every alert is parsed (BankAlert::Parser) into bank, amount, debit/credit
direction, date, last four digits, merchant and reference. Major Indian banks are
recognised by sender id/domain (HDFC, ICICI, SBI, Axis, Kotak, IDFC FIRST, YES,
Canara, PNB, Bank of Baroda, Union, IndusInd, Federal, RBL, AU, HSBC, Standard
Chartered, DBS, Jupiter, Fi, Paytm), with a generic fallback. The parser refuses
to guess: an alert with no amount or no debit/credit wording is stored as failed
and shown on the page rather than creating a wrong transaction.

Parsed alerts are matched to a Sure account by bank + last-four mapping
(bank_alert_account_mappings). The last four digits from an alert are the only
reliable link because banks do not send the full account number. New alerts
import through Account::ProviderImportAdapter with source bank_alert, so
duplicates and user-protected entries behave like any other provider import;
every imported entry keeps the alert reference in extra["bank_alert"], and family
rules run after the batch.

The page at **Settings -> Bank alerts** (admin, preview-gated) has the mailbox
form, the relay URL, mapping management, an unmatched/failed review list with
Assign/Retry/Ignore, and the last 30 alerts. Unmatched alerts can be assigned in
one click, which also remembers the mapping for that bank + last four.

Schema: three new tables (bank_alert_mailboxes, bank_alerts,
bank_alert_account_mappings). The mailbox password is encrypted at rest when
Active Record encryption is configured, like provider credentials. Data
enrichment accepts bank_alert as a source so imported names/notes are recorded
normally.

Verification: 45 new tests (parser formats, ingestor idempotency and mapping,
mailbox sync with a fake IMAP client, the scheduled job, the settings controller
and the relay controller) plus a real Chromium session: saved the mailbox, added
a mapping through the account dropdown, assigned an unmatched alert, and saw the
imported entries on the HDFC account ledger. A local fake IMAP server delivered
three bank emails end to end: three alerts imported, correct signed amounts and
dates, one mapping per bank.

Deploy note: this one needs the migration (bin/rails db:migrate) and an app
restart. No asset rebuild. Enable preview features in Settings -> Preferences to
see the page. Gmail needs 2-Step Verification plus an App Password; the folder
field takes the Gmail label name the filter moves alerts into.

# 32. Monthly e-statements replace the SMS relay (2026-11-28)

> **Superseded in part (2027-01-02):** Automatic PDF statement ingestion from
> the mailbox was removed in §51, along with the PDF statement password field.
> The manual **Parse a statement offline** box and offline parser remain.

The owner's bank (AU Small Finance) does not send per-transaction alerts; it
emails a **password-protected PDF statement once a month**. The phone/SMS relay
was therefore removed (token column dropped, endpoint and settings section
deleted), and the mailbox now handles statements:

- An email with a PDF attachment is no longer parsed as an alert. It is stored as
  a normal `AccountStatement` (source `email`) and gets a `PdfImport`, so it
  appears in the Imports page for AI extraction and the usual review/publish
  step.
- Password-protected PDFs are decrypted with `Pdf::Decryptor` (HexaPDF) before
  any AI provider sees them; OpenAI/Anthropic both receive a readable copy. The
  password lives encrypted on the mailbox and is copied to the import.
- A duplicate delivery of the same attachment is recognised by the statement
  SHA-256 checksum and reuses the existing import.
- Alerts are still supported for banks that do send them; an email with a PDF
  takes the statement path, everything else takes the alert path.

Owner setup: Settings → Bank emails → mailbox details, the Gmail label/folder,
and the statement PDF password. The AU password format is the 8-digit customer
ID + first four letters of the name + date and month of birth (for example
ABHI0612); the exact string is stored once and reused every month.

Verification: decryption round-trip tests (right and wrong password), statement
email importer tests (creation, duplicate, invalid PDF), mailbox-sync routing
test, and the settings page rendered in Chromium with the statement password
field and no relay section. Existing bank-alert tests remain green.

# 33. Offline statement parsing and a daily mailbox check (2026-11-28)

Monthly e-statements do not need a ten-minute poll. The mailbox job now runs
once a day (01:00 UTC / 06:30 IST) and the settings copy says so.

The statement importer tries a local parser before any AI call:

- `Pdf::TextTable` groups the PDF's positioned text runs into rows and cells.
- `BankStatement::Formats` holds one small class per bank layout. AU Small
  Finance is detected from the sender/domain or the statement header; adding a
  bank means adding a format with its column names, not touching the parser.
- `BankStatement::TableParser` maps cells to date, description, reference,
  withdrawal/debit, deposit/credit and balance columns and returns import rows.
- When a format matches, the import is filled from those rows and the AI job is
  not enqueued. Unknown banks still fall back to AI until their format is added.

The AU sample PDF received is encrypted, so its exact column names still need
verification with the statement password before the AU format can be final.
The parser infrastructure and its tests are in place meanwhile.

# 34. AU statement verified end to end (2026-11-28)

A real 9-page AU Small Finance statement was parsed offline after the owner
supplied its password:

- 137 transactions extracted from AU's "Date | Description/Narration |
  Withdrawals | Deposits | Balance" table.
- Parsed debit total, credit total and closing balance exactly matched the
  statement summary.
- No AI provider was called; the created PdfImport had 137 rows and the summary
  "AU Small Finance Bank statement parsed offline".
- AU masks the account number to its last three digits. The parser uses those
  three digits only to narrow an existing last-four mapping; if several AU
  accounts match, it leaves the account for the owner to choose once rather than
  guessing.

The password itself is never stored in the repository or in test fixtures.

# 35. Income-tax calculator, first slice (2026-11-28)

The planning page already had tax-readiness and capital-gains cards but no
estimate. The first calculator slice adds:

- Versioned rules in `config/tax/india/2025-26.yml` and `2026-27.yml`:
  slabs, standard deduction, 87A rebate and marginal relief, surcharge bands,
  cess, capital-gains rates, and deduction caps. A Budget change is a YAML edit.
- `FinancialPlanning::Tax::Calculator`: old vs new side by side, HRA exemption,
  Section 44ADA professional income, listed-equity STCG/LTCG, TDS/advance tax,
  effective rate, slab-by-slab bars, and the old-regime deduction break-even.
- `TaxProfile#calculator_inputs`: one JSON document for salary, rent, other
  income and taxes paid. The existing decimal deduction columns remain the
  single source for 80C/80D/NPS/HRA/home-loan interest, so the profile card and
  calculator cannot disagree.
- The `/tax_calculator` page, linked from the tax-profile card, with a form and
  side-by-side results. Preview-gated like the rest of the planning page.
- Golden tests from the researched worked examples: 12L, 25L, 15L plus gains,
  12.8L/13L marginal relief, 50L/50.75L surcharge, HRA, 44ADA and break-even.

Still to build from the same research: salary-slip upload/extraction, the
tax-saving suggestion list, and consolidating the existing capital-gains cards
with the calculator's special-rate treatment.

# 36. Salary slip upload and tax suggestions (2026-11-28)

The calculator now accepts a salary-slip PDF on the same page. The file is
attached to the person's TaxProfile and a background job extracts salary and
deduction amounts:

- Text PDFs are read locally first with the existing PDF text extractor. A small
  label mapper finds Basic, HRA, DA, Gross Earnings, TDS and employee PF.
- Only when the local pass cannot find a gross amount does it ask the configured
  LLM provider for a JSON mapping. The page says clearly that this can happen.
- Extracted values only prefill the form. They are written to the profile but the
  owner still presses Update estimate after checking them.
- A failed or scanned slip records a readable error instead of leaving the page
  silent; the file is limited to 10 MB.

The estimate also shows "Ways to improve this estimate": old-regime break-even
headroom across 80C, 80D, NPS, home-loan interest and 80TTA; the employer NPS
14%-of-Basic+DA allowance available in both regimes; and an HRA prompt when rent
is entered but Basic/DA details are missing. These are prompts, not product
recommendations.

Still to do: consolidate the separate capital-gains planning card with the
calculator's special-rate treatment, and add a persistent tax-saving checklist.

# 37. Indian brand icons and transaction-based tax prefill (2026-11-28)

- Bundled local PNG marks for AU Small Finance Bank, Zerodha, Zerodha Coin,
  HDFC, ICICI, Axis, SBI, Kotak, IDFC FIRST, YES, Bank of Baroda, Canara,
  IndusInd, RBL, DBS, HSBC, Jupiter, Fi Money, Paytm, Groww and Upstox.
  Account names/institutions resolve to these before Brandfetch or a provider
  fallback, so the icons work without Brandfetch configured. Uploaded account
  logos still take precedence. Kite's provider card uses the bundled Zerodha
  mark. Production needs the normal `assets:precompile` step so Propshaft can
  fingerprint the new files.
- The tax calculator can now scan the financial year's accessible transactions
  by category/tag names for 80C, 80D, NPS, home-loan interest, rent and advance
  tax. It fills the larger of the scanned or already-declared amount and keeps a
  last-scan summary on the profile. It is explicitly a prefill: categories and
  tags are not proof of eligibility, and statutory caps still apply.

# 38. Tax calculator completion pass (2026-11-28)

- Regime cards now show both effective and marginal slab rates.
- The tax page has a persistent checklist (80C, 80D, NPS, HRA, advance tax,
  proofs), stored per financial year in TaxProfile#calculator_inputs.
- The capital-gains estimate card links to the calculator, and the calculator
  can prefill STCG/LTCG from the existing FIFO estimate, so the two views use one
  source.
- Transaction prefill fills deductions/rent/advance tax from category/tag names.
- Account logo upload/picker controls were removed from the account form;
  bundled Indian icons and automatic fallbacks remain.
- Salary-slip upload, local extraction, AI fallback, family-scoped attachment
  authorization and suggestions are in place.
- Full suite after these changes: 14,854 runs, 0 failures, 0 errors.

# 39. Audit pass and bug fixes (2026-11-28)

- Brakeman: no warnings after replacing the account_id mass-assignment path with
  an explicit family-scoped account parameter.
- Fixed an unknown age band silently charging zero old-regime tax; it now falls
  back to below-60.
- Capped 44ADA presumptive income at 75 lakh of receipts and added employer NPS
  to old-regime deductions (10% of Basic + DA).
- Used the senior 80D cap in the optimiser's headroom.
- Removed the two system tests for the removed logo picker; the remaining account
  logo fallback test still covers the browser image error path.
- Full suite: 14,856 runs, 0 failures, 0 errors. Brakeman, RuboCop and ERB lint
  clean for the touched files.

# 40. Bug-fix pass (2026-11-28)

- 44ADA above ₹75 lakh receipts no longer applies the 50% deemed rate to a
  truncated base. The calculator uses full receipts and shows a warning that
  actual expenses or a CA are needed.
- AI salary-slip fallback amounts such as "1,50,000" are normalised instead of
  becoming zero.
- Account system tests after removing the logo picker: 10 runs, 0 failures.
- Full Rails suite: 14,858 runs, 94,477 assertions, 0 failures, 0 errors.

# 41. Full audit pass (2026-11-28)

Checks run:

- Full Rails suite: green (latest count recorded at the end of this pass).
- System account tests after removing the logo picker: 10 runs, 81 assertions,
  0 failures.
- Brakeman: 0 security warnings.
- RuboCop Lint-only across app and lib: 1552 files, no offenses.
- ERB lint across all 787 views: no errors.
- Zeitwerk: all autoload paths OK.

Fixes from the audit:

- 44ADA above the 75 lakh receipts limit now uses full receipts and warns
  instead of applying the deemed rate to a truncated base.
- AI salary-slip amounts with commas/rupee symbols are normalised.
- Zerodha Coin icon matching no longer catches unrelated accounts such as
  Coinbase.
- Unknown age band falls back to below-60 rather than returning zero old-regime
  tax; employer NPS is allowed in old-regime deductions; senior 80D headroom is
  used for older taxpayers.
- Bank mapping no longer takes account_id through mass assignment.

# 42. Bug-fix follow-up (2026-11-29)

- TaxProfile now validates `financial_year` against the available tax configs and
  `age_band` against the three supported bands; the calculator form shows the
  validation error instead of silently returning no result.
- Fixed a date-dependent controller test: it now asserts the specific credit-card
  "due on" label rather than the bare "November 26, 2026" text, which could
  collide with a fixture transaction as the calendar moved.
- Full Rails suite: 14,860 runs, 0 failures, 0 errors.

# 43. Complete system-test run (2026-11-29)

- `bin/rails test:system` with one worker completed every system test: **330
  runs, 1,743 assertions, 0 failures, 0 errors, 0 skips**.
- One warning, "test is missing assertions" for the existing-trade auto-save
  case, was fixed by asserting the saved fee after the eventually block.
- The earlier onboarding failure did not reproduce in the sequential complete
  run; it was a parallel-run flake, not an application failure.
- Full Rails suite remains green from the same working tree: 14,860 runs.

# 44. Optimisation pass (2026-11-29)

- Nightly insight generation now builds one IncomeStatement and one BalanceSheet
  per family and passes them to every generator. Measured on the local demo
  family: 59 SQL queries for the old per-generator behaviour vs 45 now (about
  24% fewer), with the same insights.
- Provider imports memoize the family's investment-contribution category once
  per adapter instead of resolving it for every qualifying row.
- No query semantics or displayed figures changed. Full Rails suite: 14,860
  runs, 0 failures.

# 45. Wealth page consolidation and exchange-rate memoisation (2026-11-29)

- Request-scoped memoisation for single and batch exchange-rate lookups; writes
  clear the memo so a corrected rate is never stale within the same request.
- IncomeStatement totals are remembered per period and account scope for the
  length of a request.
- FIRE reuses the page's SavingsRate and WealthProjector; tax cards share tax
  readiness, the capital-gains estimate, preloaded tax profiles, and the
  family-wide FIFO tax-lot engine when the owner's account set matches exactly.
- Wealth page in the test environment measured 158 SQL queries after the work.
- Full Rails suite: 14,864 runs, 94,493 assertions, 0 failures.
- Wealth page screenshot: `tmp/wealth-page.png` (temporary artifact, not committed).
- Changes not pushed until this consolidation is reviewed.

# 46. Current state — 2026-12-30

All changes below are pushed to `origin/main`. Latest feature commit:
`248f818c9`. The lazy-chart Brakeman allow-list fix and this documentation
update are at the tip; check `git log -1` for the exact commit.

## 46.1 Mobile and ADHD-friendly dashboard roadmap

- **Needs attention / All clear** dashboard card:
  - uncategorized transactions
  - bank alerts needing review
  - failed imports
  - suggested recurring transactions
- **Automation health** one-liner for the bank-email mailbox.
- Mobile navigation, 44px touch targets, PWA shortcuts, dashboard quick-add,
  320px/390px/landscape coverage, lazy mobile account sidebar.
- Mobile-only lazy chart frames and mobile user-agent sidebar skip. See
  `docs/comprehensive-dashboard-roadmap.md`.

## 46.2 Performance

Measured in-process dashboard server time (not browser wall time):

- Before: **~367 ms / 100 SQL queries**.
- After mobile optimizations: **~173 ms** on an iPhone user agent, about
  **53% faster**; desktop remains eager at roughly **343 ms**.
- In-memory cache sample: **~288 ms**.
- Follow-up: the Brakeman dynamic-render warning introduced by the lazy chart
  endpoint was fixed with an explicit partial allow-list.
- **2026-12-30 desktop lazy-chart pass:** the six heavy cards now defer data and
  markup behind frames on every viewport. A 25-request warm-process benchmark
  went from **174.5 ms / 72 queries** to **87.0 ms / 50 queries** median
  (p90 203.2 → 114.9 ms; response bytes 349,620 → 226,506). Dashboard plus all
  six frames also dropped (351.8 → 275.3 ms; 198 → 176 queries).

Full baseline, methodology, codebase hotspots, LOC counts and reduction
opportunities: `docs/codebase-review.md`.

## 46.3 AU Bank email alerts

- Verified sender from the owner's inbox: `cbsalerts@au.bank.in`.
- Example body: `Your AU A/C X2996 has been debited by INR 113.00 on
  29-DEC-2026 towards UPI/DR/672997956675/MR KISHAN SINGH/N. Available
  Balance: INR 2,269.43`.
- `BankAlert::Parser` now recognizes the sender, parses the UPI reference and
  merchant (including merchants followed by bank/suffix segments), plus the
  amount, date, last-4 and balance.
- Regression fixtures: `test/fixtures/files/bank_alerts/31_au_email_upi_debit.txt`
  through `33_au_email_upi_bank_suffix.txt`.
- Documented in `docs/financial-planning/indian-bank-alerts.md`.

## 46.4 AU statement PDF import

- `BankStatement::Formats::AuSmallFinance` is the AU-specific statement layout.
  The generic PDF/table pipeline is `BankStatement::OfflineParser`,
  `BankStatement::TableParser`, `Pdf::TextExtractor` and `Pdf::TextTable`.
- Real 5-page AU statement verified: **88 transactions**, debit total
  **₹43,224.76**, credit total **₹13,970.00**, matching the statement.
- `PdfImport#process_offline` parses supported statements without AI, assigns a
  mapped AU account, generates rows, and reuses existing duplicate checks.
- Manual upload auto-publishes when the account is mapped and rows are
  publishable; otherwise it lands on the review screen to choose the account
  once.
- Bank Alerts settings now has a **Parse a statement offline** box above
  **Bank accounts**.
- Duplicate behavior:
  - identical PDF re-upload returns the existing statement/import and adds
    nothing;
  - an existing transaction in the account is matched by account + amount +
    currency + date within 3 days, marked reconciled and skipped;
  - verified with the real PDF: one pre-existing ₹113 transaction on 29 Dec
    reduced the import from 88 to **87 new rows**.

## 46.5 Verification at this state

- Full Rails suite at the integrated 2026-12-30 pass: **14,967 runs, 94,867
  assertions, 0 failures, 0 errors, 38 skips**.
- Targeted integrated unit tests: **219 runs, 912 assertions, 0 failures**.
- Targeted dashboard/mobile system tests: **14 runs, 62 assertions, 0 failures**.
- Brakeman after the lazy-chart allow-list fix: **0 security warnings**.
- RuboCop on touched files and ERB lint on touched templates: clean.

## 46.6 Still open

- Re-run the full suite at the final tip (fix or accept the year-end German
  date-test failure separately).
- Desktop lazy charts/chart-data caching remain the larger performance lever;
  the mobile dashboard target is met, the global app target is not.
- Statement transaction names are still raw UPI narration; amounts, dates,
  references and balances are parsed correctly.
- AU account mapping is needed for fully automatic PDF import; create it under
  Settings → Bank emails → Bank accounts.
- See `HANDOFF.md` for the active working context and suggested next steps.

# 47. Optimization and bug-fix pass (2026-12-30)

## 47.1 Desktop dashboard lazy loading

- Heavy dashboard cards now lazy-load their data and markup on every viewport
  (not just phones). `PagesController#section` loads only the statements that
  one card needs, and the section builders accept `defer_data:`.
- Verified 25-request warm-process benchmark: median **174.5 ms → 87.0 ms**
  (~50% faster), p90 **203.2 → 114.9 ms**, queries **72 → 50**, response
  **349,620 → 226,506 bytes**.
- Dashboard plus all six frames also reduced: 351.8 → 275.3 ms and 198 → 176
  queries. The page now emits explicit allow-listed frames; Brakeman is clean.

## 47.2 Bugs fixed from AU import review

- **Permission fix:** auto-assignment now filters bank mappings to accounts
  writable by the uploading user, and auto-publish requires
  `accounts_writable_by?`. A read-only shared member can upload but cannot
  auto-assign or publish through someone else's mapping.
- **DocumentImport isolation:** the offline AU parser and auto-publish only run
  for the dedicated `PdfImport` upload option; `DocumentImport` PDFs stay on
  the AI/document path.
- **Reference preservation:** offline statement transactions now put the
  parsed UTR/cheque reference into row notes, matching the AI extractor.
- **Oversized statement:** auto-publish rescues `Import::MaxRowCountExceededError`
  and returns to the import with an error instead of raising a 500.
- **Year-end date test:** fixed the German localization expectation to use the
  same year-aware short format as `BillsHelper#bills_upcoming_date`. This was a
  test bug, not an app bug.
- **Sidebar cache key:** reuses the request-memoized
  `Current.account_share_version` instead of issuing the same AccountShare
  COUNT/MAX query again.

## 47.3 Verification

- Full Rails suite: **14,967 runs, 94,867 assertions, 0 failures, 0 errors,
  38 skips**.
- Integrated targeted unit tests: 219 runs, 912 assertions, 0 failures.
- Dashboard/mobile system tests: 14 runs, 62 assertions, 0 failures.
- RuboCop on changed files and ERB lint on touched templates: clean.
- Brakeman: 0 warnings.

# 48. Second parallel optimization pass (2026-12-30)

Four parallel teams plus a bug reviewer worked on disjoint files. Full Rails
suite at the integrated tip: **14,984 runs, 94,940 assertions, 0 failures,
0 errors, 38 skips**. Brakeman: **0 warnings**. RuboCop and ERB lint clean.

## 48.1 Performance

- **Transactions:** the hidden Upcoming tab and filter popover are lazy-loaded;
  measured page average **399.5 -> 274.8 ms**, queries 85.5 -> 81.0.
- **Bills:** eager-load recurrence rules/accounts. Overview **85 -> 56 queries**,
  all-bills **71 -> 41**, recurring settings **14 -> 9**.
- **Sidebar:** each account-group body renders once and is reused in the
  classification and all panels. Sidebar **32.5 -> 26.2 ms**, group partials
  **20.5 -> 11.3 ms**, group renders 18 -> 9; normalized DOM equivalent.
- **Reports:** net-worth, multi-month trends, and preview spending sections
  load through Turbo frames. Initial response skips net-worth metrics (31 SQL
  in the synthetic profile), multi-month trend totals, and preview baseline
  queries.
- **Dashboard:** deferred outflows-donut data and balance-sheet classification
  groups from first response. Warm median **161 -> 96 ms**, cold **489 -> 345 ms**;
  with the cashflow sankey hidden, **50 -> 39 queries**.

## 48.2 Bugs fixed

- Exact read-only last-4 AU mapping no longer falls through to a writable
  last-3 mapping; last-3 fallback requires uniqueness across all mappings.
- Statement tables with a single signed Amount column and a separate Dr/Cr
  indicator are supported; zero-row detected tables emit DebugLogEntry.
- Oversized auto-published statements return to the import with an error.
- Report category links inside lazy frames navigate to the full page.
- Report preview section frame requests enforce preview gating.
- The transactions upcoming endpoint returns 404 when recurring transactions
  are disabled.
- German year-end due-date test uses year-aware formatting.

## 48.3 Verification notes

- Full Rails suite at integrated tip: **14,985 runs, 94,951 assertions,
  0 failures, 0 errors, 38 skips**.
- Integrated targeted unit run: **589 runs, 2,812 assertions, 0 failures**.
- Each page lane ran its own targeted controller/helper/system tests; see
  docs/codebase-review.md and the commit history.
- A transient system-test tooltip flake in the spending-vs-normal test passed
  on immediate rerun; the report-changes link test was added and passes.

# 49. Follow-up fixes and test-suite trim (2026-12-31)

## 49.1 Bugs fixed

- Lazy dashboard sections with no data remove their card via a Turbo Stream
  instead of returning 404 and showing "Content missing". The section
  endpoint rejects non-lazy keys.
- The mobile sidebar receives the active account id, keeping active highlight,
  expanded group state and fragment cache key aligned with the page.
- Transaction search keeps active filters before the lazy filter popover
  opens; Clear filters leaves the Turbo frame.
- Report section frames enforce the index's empty/inaccessible visibility
  rules; report multi-month and print tests use `last_6_months` so they pass
  in January.

## 49.2 Test-suite trim

- Removed **1,333 lines of test code** (262,626 -> 261,293) without dropping
  any test or assertion in the refactored scopes.
- Provider controller tests: six shared request/assertion helpers cover 75
  repeated panel checks; 27 files went 11,151 -> 10,809 (-342); net -286 with
  the 54-line helper and two setup lines.
- Table-driven cases: OAuth registration requests, Valuation::Name, QIF dates,
  financial-planning cards, Binance ticker parsing, Enable Banking
  import/balance/dedup, SimpleFIN balance mapping, CoinStats matching (-1,047).
- Eight regression tests were added alongside the bug fixes, so the suite is
  1,236 lines smaller than before this round.

## 49.3 Verification and size

- Full Rails suite: **14,991 runs, 94,976 assertions, 0 failures, 0 errors,
  38 skips**.
- Affected browser tests: **37 runs, 157 assertions, 0 failures**.
- RuboCop: 3,410 files inspected, no offenses. Brakeman: 0 security warnings.
  ERB lint and Biome: clean on changed files.
- Production source: **287,278** lines; test Ruby: **261,293** lines; total:
  **548,571** lines. See `docs/codebase-review.md`.

# 50. Extended bug audit (2026-12-31)

## 50.1 API and access control

- Trades, valuations, transaction update/delete and imports API now enforce
  account-share and write permissions; read-only/annotate-only shares cannot
  bypass restrictions.
- Cross-family category, merchant and tag ids are rejected; invite-code claim
  is locked and atomic; import preflight is scoped to accessible accounts.
- Removed stale trade category handling (column no longer exists): trade
  create/update with `category_id` returns 422 instead of a 500; report
  category filters skip trades; OpenAPI regenerated.

## 50.2 Imports, statements, alerts and sync

- Dr/Cr table parser no longer maps the indicator to debit/credit aliases and
  drops the Amount column.
- SureImport cannot re-publish terminal imports; emailed statements refresh
  status, store bank key/last4 and remember mappings; mapping updates validate
  types from persisted mappings.
- Assistant bank-statement imports are statement/account scoped and sync
  mappings.
- Bank alerts deduplicate across SMS/email via the parsed bank reference; long
  and grouped masked account numbers parse; failed attachments surface;
  redelivered alerts no longer re-trigger rules.
- Sync post-processing runs at most once; SnapTrade activity errors clear the
  pending flag.

## 50.3 Planning, goals and budgets

- Savings-rate monthly series matches headline rules when contributions are
  not treated as spending; portfolio allocation uses total portfolio value
  including cash; emergency-fund and debt summaries honour
  `include_in_finances`.
- Private linked accounts are hidden from goal show, pledges, plan hub,
  financial-planning aggregate surfaces, budget earmarks and family insights;
  assistant goal creation is user-scoped.
- Goal priority/inflation are editable in the form and permitted params.
- Custom month-start budget Today links/picker periods resolve correctly;
  partial budget-category updates preserve an omitted allocation.

## 50.4 Performance and verification

- Transactions index now checks cached projected-recurring ids without loading
  the records; the Upcoming frame loads full records in its own request.
- Full Rails suite: **15,078 runs, 95,467 assertions, 0 failures, 0 errors,
  38 skips**.
- Targeted goal/import browser tests: **8 runs, 35 assertions, 0 failures**.
- Full RuboCop: **3,413 files inspected, no offenses**; Brakeman 0 warnings;
  ERB lint clean. Current code size: production **287,740**, tests **263,134**,
  total **550,874** lines.

# 51. Bank-email PDF ingestion removed (2027-01-02)

## 51.1 Decision

AU transaction alerts now arrive by email, so automatic statement-PDF ingestion
from the bank mailbox is no longer wanted. The owner explicitly asked to keep
the manual **Parse a statement offline** box on Settings -> Bank emails and its
AU offline parser. Only the mailbox's automatic PDF-email path was removed.

## 51.2 What changed

- `BankAlert::ImapClient` no longer extracts PDF bodies or exposes an
  `Attachment` struct. It only flags whether a message has a PDF attachment so
  the sync can skip it. It still detects `application/octet-stream`
  attachments whose filename ends in `.pdf`.
- `BankAlert::MailboxSync` skips every message with a PDF attachment instead of
  routing it to the statement importer. `Result` no longer has a `statements`
  counter, and the statement branch, `BankStatement::EmailImporter` and its
  tests are gone.
- Settings -> Bank emails no longer shows the monthly e-statement banner, the
  PDF statement password field, or a statement counter. The PDF password was
  removed from the mailbox form, permitted params and model encryption. The old
  `statement_password` database column remains but is unused; no migration was
  added.
- Mailbox copy now asks for an alerts-only Gmail label (no marketing mail or
  statements). The alert setup step no longer mentions monthly e-statements.

## 51.3 What stayed

- The **Parse a statement offline** box remains on Settings -> Bank emails.
- `BankStatement::OfflineParser`, `BankStatement::Formats`,
  `BankStatement::TableParser`, `Pdf::TextTable`, `PdfImport#process_offline`
  and the manual Imports-page PDF flow remain unchanged. Manual PDF uploads can
  still auto-assign and publish a mapped AU statement.
- Existing imported transactions, bank alerts, statements and PDF imports are
  untouched. The owner's existing 20 imported AU transactions and the earlier
  statement imports were not deleted.

## 51.4 Operations

- Use a dedicated Gmail label containing only bank transaction alerts. The
  2027-01-02 first scan of the broad `finance.lan` label found 238 emails
  (20 AU alerts, 154 non-alert marketing/other failures, 64 unmatched, and 9
  statement imports), which is why the first check took about three minutes and
  why the picture was noisy. PDF emails are now skipped; marketing emails still
  produce failed alerts unless the label is narrowed.
- Check Now queues one scan per click. With an alerts-only label and a current
  mailbox cursor, it should finish in seconds rather than minutes.

## 51.5 Verification

- Targeted bank-alert, parser, PDF-import and import-controller tests after the
  removal and restore: **188 runs, 695 assertions, 0 failures, 0 errors**.
- Full Rails suite: **15,067 runs, 95,421 assertions, 0 failures, 0 errors,
  38 skips**.
- Bank-alert browser test: **2 runs, 6 assertions, 0 failures**.
- Full RuboCop: **3,412 files inspected, no offenses**; Brakeman 0 warnings;
  ERB lint clean. Current code size: production **287,563**, tests **262,927**,
  total **550,490** lines.

# 52. Full bank narration as the alert transaction name (2027-01-02)

## 52.1 Why

Rules match on `Entry#name`, not on the alert's short payee. The importer used
the payee as the name, so AU UPI alerts became `Blinkit`, `Anomaly`,
`Indian Clearing Co` or `Refund of 74793240`, and an AU NEFT credit became
`realization` from the email footer. The owner asked for the whole transaction
narration from the email so rules such as `ZERODHA` or `BLINKIT` can match it.

## 52.2 What changed

- `BankAlert::Parser.transaction_narration` (and the instance method) extracts
  the full narration after `towards`, `on account of`, `Info:` or
  `for payment to`. It stops before the balance, footer/security sentence, date
  clause or transfer mode.
- Examples now used as the imported entry name:
  - `UPI/DR/700157061957/Blinkit/HDFC/50200`
  - `UPI/DR/672997956675/MR KISHAN SINGH/N`
  - `UPI/CR/747932400342/Refund of 74793240`
  - `NEFT CR-UTIBN62027010253742626 -ZERODHA`
  - `SALARY-ACME TECHNOLOGIES PVT LTD` (Info narration)
- `BankAlert::Importer#entry_name` uses the narration when present, then falls
  back to the short payee and `display_name`. The cap was raised from 120 to
  255 characters. The bank alert's `payee` column is unchanged for the alert
  list.
- Existing imported entries are not renamed. The change applies to new imports
  and retries; renaming the existing rows would be a separate backfill.

## 52.3 Rule note

Contains matching is case-insensitive (`ILIKE`), so `ZERODHA` now matches
`NEFT CR-... -ZERODHA` and `BLINKIT` matches the full UPI suffix. The AU
alert narration says `Indian Clearing Co`, while the existing clearing rule
checks for `Indian Clearing Corporation Ltd`; that rule needs the wording the
alert actually sends.

## 52.4 Verification

- Targeted bank-alert, parser and ingestor tests: **80 runs, 286 assertions,
  0 failures**.
- Full Rails suite: **15,074 runs, 95,429 assertions, 0 failures, 0 errors,
  38 skips**.
- RuboCop: **3,412 files inspected, no offenses**; Brakeman 0 warnings.

# 53. Bulk ignore for bank alerts (2027-01-02)

## 53.1 What changed

- Settings → Bank emails → **Needs attention** now shows an **Ignore all**
  button when unmatched or failed alerts exist.
- It ignores every alert in the current family whose status is unmatched or
  failed, including those beyond the 20 shown. Pending, imported and already
  ignored alerts are untouched. No entries are created or deleted.
- Like the single Ignore action, it asks for confirmation and cannot be undone.
  The notice reports how many alerts were ignored.
- Implementation: `PATCH /settings/bank_alerts/alerts/ignore_all` maps to
  `Settings::BankAlertsController#ignore_all_alerts`, which updates the
  `needs_review` scope. The view uses `@attention_count` and a DS::Button.
- The page's **Last error** line is the result of the last mailbox check; using
  Ignore all does not clear it. A later check with no failures clears it.

## 53.2 Verification

- Targeted bank-alert controller and browser tests: **18 runs, 80 assertions,
  0 failures**.
- Full Rails suite: **15,076 runs, 95,440 assertions, 0 failures, 0 errors,
  38 skips**.
- RuboCop: **3,412 files inspected, no offenses**; Brakeman 0 warnings; ERB lint
  clean. Current code size: production **287,629**, tests **263,014**, total
  **550,643** lines.

# 54. Upstream main merged and verified (2027-01-02)

## 54.1 What was done and where it lives

- Merged upstream `we-promise/sure` `main` at `29289e0b7` (2 Jan 2027)
  into fork `main` (`276713e6f`) on a separate branch
  `sync/upstream-20270102`, checked out at
  `/root/Sure-FinancialPlanning-upstream-sync`.
- The verified sync branch was fast-forwarded into local `main` and pushed to
  `origin/main` on 2027-01-02 (the deployed code commit is `72ffa40c5`;
  subsequent repository commits are documentation only). CT105 was deployed
  from that commit.
- Merge base was `e658686d5`. The merge brings in **1,509 upstream commits**
  and changes **5,122 files** (+412,079 / -57,403), including **91 new
  migrations** (589 migration files total). **103 conflicts** were resolved.
  The merge commit is `fba9cb20d`; integration fixes and test adaptations
  are in the commit after it, `c8c5f2d20`.
- **Deployment:** CT105 now runs the merged code from `72ffa40c5` on Ruby
  3.4.13 (Puma 7.2.5, Sidekiq 8.0.5). Migrations are at 589 versions
  (latest `20261229183000`) and 190 tables; encryption backfill completed
  (version 14). See §54.6 for the deployment record and backups.
- A backup of the old `main` is the local branch
  `backup/main-before-upstream-sync-20270102`.

## 54.2 What was preserved and what changed

Fork features kept (checked after each conflict):

- Bank alerts: mailbox ingestion, the needs-attention list, single Ignore and
  Ignore all, full bank narration as the transaction name, AU sender parsing
  and the manual offline AU statement parser. Automatic PDF attachment
  ingestion stays removed.
- Kite/Zerodha: provider metadata and connection declaration, connection
  status, account lists and sync scheduling.
- Tax calculator and prefill, financial-planning (savings-rate, FIRE, budget)
  pages and Ruby planning math.
- Lazy dashboard cards and lazy report sections, extended to upstream's new
  cash-flow donut; report frame URLs still carry the filters, trend category
  IDs and granularity.
- API permission and read-only fixes, mobile navigation and ADHD/mobile UX,
  the encryption backfill and CSP-safe file-upload forms.

Upstream changes now present include the cash-flow donut, provider connection
declarations and metadata, RubyLLM AI transports, browser web-push support and
the other changes in the 1,509 commits. New gems include `web-push`,
`ruby_llm`, `ruby-vips` (needs libvips on the host), `posthog-rails` and
Minitest 6.

## 54.3 Migration compatibility

- Upstream added `20261128120000_add_credit_limit_to_credit_cards.rb`, but
  the fork's production database already recorded `20261128120000` for
  `create_bank_alert_ingestion.rb`. The credit-limit migration was renamed
  to `20261128120050_add_credit_limit_to_credit_cards.rb` so no production
  migration version is reused or re-run.
- Fresh database: all migrations ran; **589 migration files**, **190 tables**
  (including the two Rails metadata tables), schema version
  `2026_12_29_183000`; `db/schema.rb` was regenerated.
- Production dump copy: restored the local copy of the live dump into a
  scratch database and ran `db:migrate`; it finished with all **589
  migrations** and **190 tables**. The real production database was not
  touched during merge validation; it was migrated during the 2027-01-02
  deployment (§54.6).

## 54.4 Integration fixes made after the merge

- **Lazy loading:** added `cashflow_donut` to the dashboard lazy sections and
  section renderer; report frame `src` queries carry the full current query
  (filters, category IDs, granularity). Controls inside report frames
  (spending category links, category-trend Apply/clear and month/year toggle,
  monthly month links) navigate as a full page so the URL updates as upstream
  expects.
- **Kite:** metadata and connection declaration moved into
  `Provider::KiteAdapter`; `Family::KiteConnectable` exposes `kite_items`;
  `KiteItem#sync_later` and `#syncing?` restored.
- **Imports and AI:** `ImportBankStatement` uses upstream's validation path
  (no extra account-statement permission guard); `use_ai_routes` added to the
  DocumentImport controller test.
- **Security:** `Security#price_data_provider` no longer calls
  `provider_for(nil)`; `pdf-reader` loads lazily through the optional-gem
  autoload instead of at boot; inline `onchange` handlers in the import and
  bank-alert upload forms were replaced with the `auto-submit-form`
  controller.
- **Encryption backfill:** manifest version 14 adds `bank_alert_mailboxes`
  (`imap_password`), `kite_accounts` (raw payloads), `kite_items`
  (`access_token`) and `imports` (`PdfImport#pdf_password`, the STI table
  name). The backfill test checks the exact STI class first, then the base
  class.
- **Caching and planning:** removed unsafe request memoization from
  `Current#account_share_version` and the exchange-rate provider;
  `FinancialPlanning::PortfolioAllocation` excludes the new cash row;
  `PortfolioReturn` uses upstream's buys/sells; `SureImport#publish` runs
  `import!`, schedules `family.sync_later` and marks complete with the
  existing guards.
- **Tests:** updated fork tests for upstream's password-policy fixture
  password, Minitest 6 nil assertions, lazy dashboard/report frames and
  upstream's API error messages; fixed the two RuboCop layout offenses and the
  missing final newlines.

## 54.5 Verification

- Final full Rails suite: **27,446 runs, 293,422 assertions, 0 failures, 0
  errors, 34 skips** on a fresh test database at the final commit.
- Targeted browser tests: three batches (143, 46 and 74 runs) covered bank
  alerts, providers, imports/PDF reading, dashboard cards/layouts/chart
  resize/touch, reports, cash-flow preview, mobile pages, sidebar and
  onboarding. Every failure found was fixed; the final reruns were **18 runs,
  191 assertions**, **13 runs, 137 assertions** and **25 runs, 241 assertions**
  (all 0 failures, 0 errors).
- RuboCop: **4,414 files inspected, no offenses**.
- Brakeman: **0 security warnings**, 0 errors, 8 ignored warnings (one
  obsolete ignore entry, not a failure).
- ERB lint on `app/views` and `app/components`: no errors (986 files). The
  full `--lint-all` command also scans `vendor/bundle` gem templates, which
  are not application code.
- `bin/rails zeitwerk:check`: exit 0 (only the expected test-preview
  directory warning).
- Code size (final): production **357,217** lines (app Ruby 266,650; ERB
  56,241; app JS 25,145; app CSS 1,663; lib Ruby 3,005; config Ruby 4,513);
  tests **456,965**; repository total **814,182** lines. These supersede the
  pre-merge counts in §53.2.

## 54.6 Deployment record and remaining notes (2027-01-02)

- Deployed CT105 from main at `72ffa40c5`; `origin/main` was pushed to the
  same commit (subsequent commits are documentation only).
- Ruby **3.4.13** was installed under `/root/.rbenv/versions/3.4.13` by
  copying the prebuilt `/opt/ruby-3.4.13` from CT110; `/opt/ruby-3.4.13`
  symlinks to that version. `bundle install` installed the merged gems;
  libvips was already present.
- The database and storage were backed up before the deploy and again before
  the backfill. `bin/deploy` rebuilt Tailwind/assets, ran `db:migrate`
  (589 migrations, 190 tables), and restarted both services.
- Its built-in 5-second smoke curl returned HTTP 000 because Puma needed about
  six seconds to bind on this small host. Manual checks after boot: `/`
  redirects to `/sessions/new` (200), the sign-in page returns 200, and
  `/assets/tailwind-5bd6150f.css` returns 200. Both services are active.
- Encryption conversion: `bin/rails "security:backfill_encryption[100,1]"`
  (dry run) and `[100,0]` (write) both exited 0 with `failed_count: 0`;
  9 rows were updated (1 bank_alert_mailboxes, 2 kite_accounts, 3 sessions,
  3 users). `Setting.encryption_backfill_completed_version` is now 14.
- Backups kept on CT110 (mode 600): `/root/sure_prod_before_upstream_20270102.dump`,
  `/root/sure_storage_before_upstream_20270102.tar.gz` and
  `/root/sure_prod_before_backfill_20270102.dump`; restore with the matching
  PostgreSQL 16 `pg_restore` on CT105.
- Future redeploys: `bin/deploy`'s 5-second smoke probe can race Puma startup;
  expect a false `HTTP 000` and check the app manually before rolling back.
