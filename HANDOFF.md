# Handoff — bug audit continuation

Last updated: 2026-11-30 (Asia/Kolkata)

## Where things stand

- Repository: `/root/Sure-FinancialPlanning`
- Branch: `main`
- Working tree: clean
- Latest code commit: `fa2e8847f` (this handoff update is the commit after it)
- Full Rails suite at this commit: **14,912 runs, 94,609 assertions, 0 failures, 0 errors**
- System tests at this commit: **330 runs, 1,744 assertions, 0 failures, 0 errors**
- Brakeman: 0 warnings. RuboCop: every changed file clean.
- `bin/rubocop` still reports 4 pre-existing offenses in `config/routes.rb`,
  `test/controllers/depositories_controller_test.rb` and `test/models/tax_profile_test.rb`
  (final-newline / class-body nits, not from these batches).
- ERB lint still reports only the pre-existing missing trailing newline in
  `app/views/tax_calculator/show.html.erb`.
- **Do not run the unit suite and the system suite concurrently** in this environment: six
  unit workers plus Chromium produce false failures (timing/DB pressure). Run them one after
  the other.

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

## Remaining audit findings: status

1. **IMAP skip — FIXED** (`edacc45c0`, plus `4af33e087` for failed fetches). Follow-up worth
   doing: no UID high-water mark, so a first sync or one after a long outage re-reads the whole
   window and marks fetched mail `\Seen`. A cursor column (last UID + UIDVALIDITY) and marking
   only imported messages as seen would bound the work.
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
- **`TaxProfile#total_declared_deductions` shows the uncapped declared sum** while the
  calculator caps each section — the card is labelled as declared inputs, not a tax figure.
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
Rails server for normal work.

## Starting an audit model in this session

`opencode-go/glm-5.3-flash` and `opencode-go/claude-haiku-5-5` are both listed by
`list_subagent_models` and both worked via `subagent` this session. Spawn a read-only
reviewer (no writes, no test runs) with a prompt that names `HANDOFF.md`, asks for
severity / file:line / evidence / concrete fix / confidence, and requires findings to be
verified against the current source. Both reviewers this session had at least one
overstated finding, so verify before changing anything. An unlimited Haiku pass (no finding
cap) was useful: it surfaced the 80D parents cap, the tax-harvesting FX-date error, the
IMAP cursor-on-failure path and the statement account-number ordering.

Worth a second look next time:

- the "no rate at all" policy across planning cards and charts;
- statement-email routing (finding 7) and the single signed Amount column (finding 9);
- debt-ETF classification in realised gains once security metadata is reliable;
- UID high-water mark for the IMAP poller.

## Cautions

- Do not trust reviewer findings blindly; earlier reviews contained at least one incorrect
  surcharge claim and one incorrect import-protection claim.
- Keep financial figures unchanged unless the bug is proven by a test/fixture.
- Preserve family tenancy and account-sharing boundaries.
- Do not include unrelated feature work in bug-fix commits.
