# Handoff — bug audit continuation

Last updated: 2026-11-30 (Asia/Kolkata)

## Where things stand

- Repository: `/root/Sure-FinancialPlanning`
- Branch: `main`
- Working tree: clean
- Latest commit: `9950e0c94`
- Full Rails suite at the latest commit: **14,882 runs, 94,530 assertions, 0 failures, 0 errors**
- The last full system-test run before the final backend batches was green: **330 runs, 0 failures**. Rerun before shipping UI/JS changes.
- Commits from this bug-fix effort:
  - `95fe64f3f` — tax relief and bank-statement edge cases
  - `e05092889` — broad audit fixes
  - `d28470313` — planning/import audit fixes
  - `9950e0c94` — duplicate statement counts and balance labels

## Critical fix already landed — do not regress

Bank alerts were importing with inverted signs. In this app:

- positive entry amount = outflow/expense
- negative entry amount = inflow/income

`BankAlert#signed_amount` now returns positive for a debit and negative for a credit. Regression coverage:

- `test/models/bank_alert/ingestor_test.rb`
- `test/controllers/settings/bank_alerts_controller_test.rb`

## Major fixes already landed

- Tax:
  - LTCG prefill no longer applies the ₹1.25 lakh exemption twice.
  - Total income includes the full LTCG for surcharge/rebate thresholds.
  - 111A STCG and 112A LTCG both use the 15% surcharge cap.
  - Non-resident taxpayers no longer receive 87A marginal relief.
  - 112A exemption applies only to listed-equity long-term gains.
  - Negative/non-numeric calculator inputs are rejected; calculator clamps defendersively.
  - Config-driven capital-gains rates and labels.
  - Dynamic Indian financial-year default (April–March).
  - Senior 80TTB headroom; old-regime 80CCD(2) 10% cap.
  - Advance-tax schedule suppressed for resident seniors with no business income.
- Statements/alerts:
  - Two-digit years no longer parse as year 0026.
  - Signed balances, overdraft signs, lakh grouping, full account numbers.
  - Generic Indian statement fallback enabled.
  - Ambiguous same-last-four bank mappings stay unmatched.
  - Blank statement password is preserved when editing IMAP settings.
  - Ignored alerts remain ignored on redelivery.
  - Cashback alerts are not rejected as two transactions.
  - Balance parsing prefers Available/Avl over a Minimum Balance footer.
- Planning:
  - Contribution/debt/premium double counting fixed.
  - FIFO tax lots apply splits after the last trade.
  - Tax-harvesting prices are bounded by `as_of`.
  - Nearest-FX fallback used by gains/harvesting/fee cards.
  - FIRE progress bar clamped at 0.
  - Tax-profile data is self/admin only.
- Imports:
  - Duplicate/pending matching excludes split children and excluded rows.
  - Import-locked/excluded trades are protected.
  - Provider identifiers are not cleared from existing holdings.

## Remaining audit findings (high value, not fixed yet)

Verify each before changing; some reviewer findings were wrong, and two reviewers disagreed about the surcharge cap (the repo tax-rule doc confirms the 15% cap applies to 111A/112A).

1. **IMAP sync can skip older messages** — `app/models/bank_alert/imap_client.rb` takes newest 50 only; `mailbox_sync.rb` advances `last_checked_at`. Paginate or use a UID cursor.
2. **Missing FX silently becomes rate 1** — `app/models/income_statement/scoped_transactions_query.rb` uses `COALESCE(er.rate, 1)`. A USD row in an INR family can be ~85x wrong. Use a nearest-rate join or exclude/flag missing rates.
3. **Goal funding double-counts shared accounts** — `app/models/financial_planning/goal_funding.rb`; `Goal#pace` is whole-account inflow, so goals sharing an account overcount.
4. **Median/average stats differ from totals** — `app/models/income_statement/family_stats.rb` and `category_stats.rb` lack the account-status and investment-activity filters used by `IncomeStatement::Totals`/`DailyExpenseTotals`.
5. **Tax profile HRA mismatch** — `TaxProfile#hra_exemption` is editable and counted in declared deductions, but `Calculator` recomputes HRA from received/rent and ignores it. Decide one source or feed the declared HRA into the calculator.
6. **Unconverted capital gains are silent** — `RealisedGains#unconverted_count` exists but `CapitalGainsEstimate`/`OwnerEstimate` do not surface it; the card can show a lower taxable gain without a warning.
7. **Statement email routing** — `BankAlert::MailboxSync#statement_message?` treats any PDF attachment as a statement and skips the alert body. Import both, or require a statement-shaped sender/filename.
8. **Provider accountable attributes are too permissive** — `Account::ProviderImportAdapter#update_accountable_attributes` mass-assigns any attribute the accountable responds to. Allow-list provider-owned fields.
9. **Optional statement layout** — `BankStatement::TableParser` supports debit/credit columns only; a single signed “Amount” column yields zero rows. Add only if a real statement needs it.
10. **Annual review sparse history** — `FinancialPlanning::AnnualReview#net_worth_start` uses the first point in a possibly sparse series; start/change can mislead.

## How to run checks

```bash
cd /root/Sure-FinancialPlanning
set -a && source .env.test && set +a
RAILS_ENV=test bin/rails test
PARALLEL_WORKERS=1 RAILS_ENV=test bin/rails test:system
bin/rubocop --only Lint app lib
bin/brakeman --no-pager --quiet
```

The app uses Minitest, Mocha, VCR, Capybara/Selenium and Tailwind. Do not start a long-lived Rails server for normal work.

## Starting the Haiku audit in the new session

The model is now enabled in Settings, but the setting **applies only to new sessions**; the session that wrote this handoff still rejected the route. In the new session:

1. Confirm the route is listed:
   ```ruby
   list_subagent_models({ provider: "opencode-go" })
   ```
   Expect `opencode-go/claude-haiku-5-5`.
2. Spawn one read-only reviewer with:
   ```ruby
   subagent(
     provider: "opencode-go",
     model: "claude-haiku-5-5",
     description: "Bug audit",
     prompt: <<~PROMPT
       Read-only audit of /root/Sure-FinancialPlanning.
       Do not modify files or run write commands.
       Focus on behaviour bugs in tax/wealth planning, bank alerts/statements,
       provider imports and income statements. Return severity, file:line,
       why it matters, concrete fix, and a bug-risk score out of 10.
       Verify suspicious claims against the code; do not assume reviewer findings are right.
     PROMPT
   )
   ```
3. Fix only verified findings. Run the full Rails suite, relevant system tests, RuboCop and Brakeman before committing.
4. Commit small, cohesive fixes. Push only when the owner asks.

## Cautions

- Do not trust reviewer findings blindly; earlier reviews contained at least one incorrect surcharge claim and one incorrect import-protection claim.
- Keep financial figures unchanged unless the bug is proven by a test/fixture.
- Preserve family tenancy and account-sharing boundaries.
- Do not include unrelated feature work in bug-fix commits.
