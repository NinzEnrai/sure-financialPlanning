# Handoff — bug audit continuation

Last updated: 2026-11-30 (Asia/Kolkata)

## Where things stand

- Repository: `/root/Sure-FinancialPlanning`
- Branch: `main`
- Working tree: clean
- Latest code commit: `3d3706b4c` (this handoff update is the commit after it)
- Full Rails suite at this commit: **14,900 runs, 94,580 assertions, 0 failures, 0 errors**
- System tests: **330 runs, 0 failures, 0 errors** on a clean idle rerun. One pre-existing
  flaky test (`PropertiesEditTest#test_can_persist_property_subtype`) fails only under a
  fully loaded suite and passes alone; unrelated to these fixes.
- Brakeman: 0 warnings.
- Ruby lint: every changed file is clean. `bin/rubocop` still reports 4 pre-existing
  offenses in `config/routes.rb`, `test/controllers/depositories_controller_test.rb` and
  `test/models/tax_profile_test.rb` (final-newline / class-body nits, not from this batch).
- ERB lint on the two changed views is clean except a pre-existing missing trailing newline
  in `app/views/tax_calculator/show.html.erb` (also present at `9950e0c94`).
- **Do not run the unit suite and the system suite concurrently** in this environment: six
  unit workers plus Chromium produced false failures (timing/DB pressure). Run them one
  after the other.

## Critical fix already landed — do not regress

Bank alerts were importing with inverted signs. In this app:

- positive entry amount = outflow/expense
- negative entry amount = inflow/income

`BankAlert#signed_amount` now returns positive for a debit and negative for a credit. Regression coverage:

- `test/models/bank_alert/ingestor_test.rb`
- `test/controllers/settings/bank_alerts_controller_test.rb`

## Fixes landed in this continuation (on top of `9950e0c94`)

| Commit | Fix |
| --- | --- |
| `d858aca99` | Income-statement median/average stats now apply the same account-status and investment-activity filters as `Totals`; report FX conversion uses the nearest recorded rate (previous day if any, else next later day) instead of exact-date-or-1, matching the balance-sheet series. The legacy equivalence SQL mirrors were updated so the refactor harness still proves parity. |
| `edacc45c0` | IMAP sync reads *every* message in the since-window in batches instead of keeping only the newest 50 (the mailbox cursor then advanced past the skipped mail, losing alerts permanently). Statement PDFs labelled `application/octet-stream` are accepted by filename now. |
| `c0d69c84d` | `CapitalGainsEstimate` surfaces `unconverted_count`; `RealisedGains#empty?` no longer hides a year whose sales all lacked FX; the capital-gains card renders the same "could not be converted" warning the realised-gains card has. |
| `fb999fb10` | Annual review measures the yearly net-worth change from the first recorded balance snapshot in the window instead of a gap-filled zero, via new `BalanceSheet#net_worth_tracked_from`. |
| `7f17336be`, `3d3706b4c` | The tax profile's declared HRA exemption now feeds the calculator when the statutory inputs are incomplete (capped by entered HRA/rent), while the statutory calculation still wins when all inputs exist; the contradictory "HRA needs Basic + DA" warning is suppressed in the declared case. |
| `da62ce2bd` | New `Goal#earmark_pace` scales the 90-day pace by the goal's backing share; `GoalFunding` uses it so two goals sharing one account no longer each claim the whole inflow. `Goal#pace` stays whole-account for the goals page, by design (see its note). |
| `73c8f504f` | Provider accountable writes are allow-listed per accountable type (currently CreditCard's provider-owned fields) instead of accepting any setter the accountable responds to. |

## Remaining audit findings: status

1. **IMAP skip — FIXED** (`edacc45c0`). Follow-up worth doing: there is still no UID
   high-water mark, so a first sync or one after a long outage re-reads the whole window
   (the regular poll window is only ~2 days) and marks fetched mail `\Seen`. A cursor
   column (last UID + UIDVALIDITY) and marking only imported messages as seen would bound
   the work.
2. **Missing FX silently becomes rate 1 — PARTIALLY FIXED** (`d858aca99`, income statement
   only). A pair with *no* recorded rate anywhere still converts at 1:1. Exact-date joins
   with the 1:1 fallback remain in `app/models/investment_statement/totals.rb`,
   `app/models/investment_statement.rb` (period-return queries),
   `app/models/portfolio/money_weighted_return.rb` and `app/models/transaction/search.rb`.
   The next step is a product decision: flag/exclude no-rate rows rather than converting at 1.
3. **Goal funding double-counts shared accounts — FIXED** (`da62ce2bd`).
4. **Median/average stats differ from totals — FIXED** (`d858aca99`).
5. **Tax profile HRA mismatch — FIXED** (`7f17336be`, `3d3706b4c`).
6. **Unconverted capital gains silent — FIXED** (`c0d69c84d`).
7. **Statement email routing — DEFERRED.** An email with any PDF attachment is still
   imported as a statement only, so an alert body in the same mail is skipped. Importing
   both risks false alert rows from statement cover text (summary amounts plus "debits");
   the current behaviour is also enshrined in `test/models/bank_alert/mailbox_sync_test.rb`.
   Needs a product decision, e.g. require a statement-shaped sender/filename before taking
   the statement-only path.
8. **Provider accountable attributes too permissive — FIXED (hardening)** (`73c8f504f`).
9. **Single signed "Amount" statement column — DEFERRED.** `BankStatement::TableParser`
   still supports debit/credit columns only and silently drops those rows. Per the earlier
   note, add it only when a real statement needs it; at minimum emit a `DebugLogEntry` when
   a detected table yields zero rows.
10. **Annual review sparse history — FIXED** (`fb999fb10`).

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
overstated finding, so verify before changing anything.

Worth a second look next time:

- declared-HRA edge cases (partial statutory inputs, declared > received);
- goal-funding FX/missing-rate behaviour on the earmark pace;
- no-rate-at-all FX conversion across reports and charts;
- the statement-email routing decision (finding 7).

## Cautions

- Do not trust reviewer findings blindly; earlier reviews contained at least one incorrect
  surcharge claim and one incorrect import-protection claim.
- Keep financial figures unchanged unless the bug is proven by a test/fixture.
- Preserve family tenancy and account-sharing boundaries.
- Do not include unrelated feature work in bug-fix commits.
