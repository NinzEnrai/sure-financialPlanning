# Codebase review and performance baseline

Measured in the sync worktree on 2027-01-02 after the upstream merge. These are
working-tree numbers, not an external audit.

## Lines of code

| Area | Lines |
| --- | ---: |
| Application Ruby | 266,650 |
| ERB templates | 56,241 |
| Application JavaScript | 25,145 |
| Application CSS | 1,663 |
| `lib/` Ruby | 3,005 |
| `config/` Ruby | 4,513 |
| **Production source total** | **357,217** |
| Test Ruby | 456,965 |
| **Repository total (source + tests)** | **814,182** |

File counts: **3,669 Ruby files** across app, lib, config and test, **1,040 ERB
templates**, **181 JavaScript files**, **589 migrations** and **1,746 test
files** plus test support helpers.

These counts include generated provider clients and historical migrations, so
they overstate the amount of hand-maintained product code.

## Largest production files

| Lines | File |
| ---: | --- |
| 2,344 | `app/models/family/data_importer.rb` |
| 2,040 | `app/models/provider/trade_republic_client.rb` |
| 2,037 | `app/models/wise_item/importer.rb` |
| 2,027 | `app/models/goal.rb` |
| 1,766 | `app/models/enable_banking_item/importer.rb` |
| 1,745 | `app/controllers/reports_controller.rb` |
| 1,697 | `app/models/investment_statement.rb` |
| 1,608 | `app/models/demo/generator.rb` |
| 1,572 | `app/models/simplefin_item/importer.rb` |
| 1,529 | `app/models/user.rb` |

Tests add another layer: the largest single test is
`test/models/family/data_importer_test.rb` at 5,586 lines.

## Static review

- RuboCop: **4,414 files inspected, no offenses**.
- Brakeman: **0 security warnings**, 0 errors, 8 ignored warnings (one obsolete
  ignore entry, not a failure).
- ERB lint on `app/views` and `app/components`: clean (986 files). Biome lint
  on `app/javascript`: no lint errors; the format check has existing baseline
  differences and was not autoformatted.
- Zeitwerk check: exit 0 (only the expected test-preview directory warning).
- Full Rails suite: **27,446 runs, 293,422 assertions, 0 failures, 0 errors,
  34 skips** on a fresh test database at the final commit.
- Targeted browser tests on the sync branch: three batches (143, 46 and 74
  runs); all failures were fixed and the affected files rerun green (final
  reruns: **18 runs, 191 assertions**, **13 runs, 137 assertions** and **25
  runs, 241 assertions**, all 0 failures/errors).

## Performance baseline

The performance figures below are the pre-merge fork baseline, measured before
the 2027-01-02 upstream merge. They were not re-measured on the sync branch.

Measured through in-process requests, not browser wall time:

| Page | Server time | SQL queries |
| --- | ---: | ---: |
| Dashboard | ~367 ms | 100 |
| Transactions | ~231 ms | not yet measured |
| Reports | ~203 ms | not yet measured |
| Budgets | ~22 ms | not yet measured |

The dashboard's slowest SQL statement is the category aggregation at about
**32 ms across 7 calls**. Most of the remaining time is view rendering, not the
database.

A request-scoped memoization of `Current` account/entry scopes reduced the
dashboard from **104 to 100 queries**. The account sidebar is lazy-loaded on
demand, and mobile user agents skip the desktop sidebar. Heavy chart cards were
initially deferred only on phones; they are now deferred on every viewport and
their data is built inside the section endpoint rather than on the first
response.

**2026-12-30 desktop benchmark (25 requests, warm local process):**

| Metric | Before | After |
| --- | ---: | ---: |
| Median server time | 174.5 ms | **87.0 ms** |
| p90 server time | 203.2 ms | **114.9 ms** |
| SQL queries | 72 | **50** |
| Response bytes | 349,620 | **226,506** |

Dashboard plus all six deferred section frames was also lower (351.8 ms → 275.3 ms;
198 → 176 queries), so deferring did not add total work. The original cold
baseline was ~367 ms; the iPhone sample after mobile work was ~173 ms (~53%
faster). These are dashboard measurements, not a global app-wide claim.

## What a real 50% target requires

A 50% improvement across the whole app is not supported by the measurements.
The realistic path is:

1. **Measure production p95**, not a single local request.
2. **Lazy-load below-fold dashboard charts** with Turbo frames so the first
   render only loads the attention card and top summaries.
3. **Cache chart data**, not rendered HTML with CSRF tokens, keyed by family,
   period, user and data version.
4. **Pass one accessible-account set** into report builders instead of
   re-querying account scopes (7 identical account queries on the dashboard).
5. **Reduce duplicate version queries** by memoizing request-scoped versions.
6. **Add query-count budgets** to dashboard/transactions tests.
7. Re-measure each change; do not claim a percentage without before/after
   numbers.

A defensible first target is dashboard p95 **under 200 ms server-side** and
transactions p95 **under 300 ms**, with a query ceiling near 60.

## Implemented performance changes

- Request-scoped memoization for `Current` accessible/annotatable entry scopes
  and the account-share version.
- Mobile account sidebar lazy-loaded on first open, removing one full account
  tree render from the initial dashboard request.
- Mobile user agents skip the CSS-hidden desktop sidebar entirely.
- Heavy mobile dashboard chart cards load through lazy Turbo frames; the iPhone
  dashboard sample dropped from ~367 ms to ~173 ms (~53%).
- Heavy dashboard cards now load through lazy Turbo frames on desktop too, and
  the first response defers their data building. Desktop median dropped from
  174.5 ms to 87.0 ms with 22 fewer queries in the measured sample.
- Dashboard attention card uses existing scoped counts and one health query;
  all-clear state avoids rendering an empty item list.

## Where lines can be reduced without losing behavior

1. **Provider code (highest leverage).** Many item controllers and importers
   repeat the same sync/link/error lifecycle. Move them onto shared base
   classes or the existing provider generator. Expect a meaningful reduction,
   but this is a multi-file refactor with provider-specific test coverage.
2. **Routes.** Provider resource blocks are repetitive. Route helpers or a
   small DSL can remove 100–200 lines without changing URLs.
3. **Tests.** The 261k-line suite is still nearly as large as the production
   code. A 2026-12-31 pass consolidated provider controller boilerplate and
   table-driven cases, removing 1,333 lines without changing test or assertion
   counts (see below). Further cuts would need shared examples or deleting
   lower-value coverage; tests are not dead weight by default.
4. **Disabled SMS path.** About 300 lines of controller/test/localization are
   behind `BANK_ALERTS_SMS_ENABLED=false`. Remove only if the second-device
   option is permanently rejected.
5. **View duplication.** Audit repeated card/table/empty-state markup and
   promote a third occurrence to a `DS::*` primitive.
6. **Large god classes.** Splitting `Goal`, `Family::DataImporter` and provider
   clients improves reviewability but usually does not reduce line count.

## Review findings

### Strengths

- Strong behavioral test coverage and clean static analysis.
- Clear PORO/service usage in planning, imports and providers.
- Existing design-system components are reused for newer UI.
- Mobile regression coverage now includes portrait, 320px and landscape.

### Risks

- Large classes concentrate change risk and make review expensive.
- Provider integration code is duplicated across many controllers.
- Dashboard rendering cost is dominated by view work; query tuning alone will
  not deliver the requested speedup.
- Feature-flagged SMS code remains in the tree despite being unusable on iPhone.
- The 50% target is currently a goal, not a measured result.

## Recommended next steps

1. Add production APM (Skylight is already referenced by the project) and record
   dashboard/transactions p50/p95.
2. Lazy-load dashboard charts and measure the first-render improvement.
3. Add a query-count regression test around the dashboard.
4. Refactor provider controllers onto shared lifecycle code, measuring test
   coverage before and after.
5. Decide whether to delete the disabled SMS path.

## Second optimization pass (2026-12-30)

Parallel agents profiled and improved several more pages. Measurements are local
test-environment samples, not production percentiles.

| Area | Change | Measured effect |
| --- | --- | --- |
| Dashboard | Deferred outflows-donut data and balance-sheet classification groups from first response | Warm median **161 → 96 ms**; cold **489 → 345 ms**; with cashflow sankey hidden, **50 → 39 queries** |
| Sidebar | Render each account-group body once and reuse it in the classification and all panels | Sidebar **32.5 → 26.2 ms**; group partials **20.5 → 11.3 ms**; group renders 18 → 9 |
| Transactions | Lazy-load the hidden Upcoming tab and filter popover | Page average **399.5 → 274.8 ms**; queries 85.5 → 81.0 |
| Bills | Eager-load recurrence rules and accounts the rows were fetching one by one | Overview **85 → 56 queries**; all-bills **71 → 41**; settings **14 → 9** |
| Reports | Defer net-worth, multi-month trends, and preview spending sections behind Turbo frames | Initial response skips net-worth metrics (31 SQL in the synthetic profile), multi-month trends totals, and preview baseline queries; frame requests run the deferred section |

Also fixed:

- Read-only exact AU last-4 mappings no longer fall through to a writable last-3 mapping.
- Bank statement tables with a single signed Amount column (and a separate Dr/Cr indicator) are parsed.
- Zero-row detected statement tables emit a DebugLogEntry.
- Report preview frame requests enforce preview gating; spending changes links escape the Turbo frame.
- The transactions upcoming endpoint respects the family recurring-transactions-off setting.

## Test-suite trim and follow-up fixes (2026-12-31)

A follow-up review found and fixed:

- Lazy dashboard cards with no data now remove their card instead of returning
  a 404 frame; the section endpoint rejects non-lazy keys.
- The lazy mobile sidebar keeps the active account id, so active highlighting,
  the open group and the fragment cache key match the page it was opened from.
- Transaction search keeps active filters before the filter popover opens;
  Clear filters now leaves the Turbo frame.
- Report section frames apply the index's empty/inaccessible visibility rules,
  and two report tests now use a six-month period instead of YTD so they still
  pass in January.

Test cleanup (no test or assertion removed):

- Provider controller tests: six shared request/assertion helpers now cover 75
  repeated panel checks. The 27 provider controller test files dropped from
  11,151 to 10,809 lines (-342); the 54-line helper plus two setup lines in
  `test/test_helper.rb` leave a net **-286**.
- Table-driven cases: OAuth registration request setup, Valuation::Name
  mappings, QIF date parsing, financial-planning card renders, Binance ticker
  parsing, Enable Banking import/balance/dedup cases, SimpleFIN balance
  mapping and CoinStats symbol matching were consolidated into generated
  test cases. These account for **-1,047** lines.
- Overall: test Ruby went from **262,626 to 261,293 lines** (**-1,333**) with
  identical test and assertion counts in every refactored scope. Including the
  eight regression tests added by the bug fixes above, the suite is **1,236
  lines smaller** than before this round.
- Verification: full Rails suite **14,991 runs, 94,976 assertions, 0 failures,
  0 errors, 38 skips**; affected browser tests **37 runs, 157 assertions, 0
  failures**; RuboCop 3,410 files, no offenses; Brakeman 0 warnings; ERB lint
  and Biome clean.

## Extended API, import, planning and goal audit (2026-12-31)

A second bug-hunt round covered authorisation, imports, background sync,
planning maths and goal privacy. Fixes:

- **API permissions:** trades, valuations, transaction updates/deletes and
  imports now enforce account-share and write permissions; foreign
  category/merchant/tag ids are rejected; invite-code claim is locked and
  atomic; import preflight is scoped to accessible accounts.
- **Trades and reports:** removed stale category handling after the trades
  category column was dropped. Valid `category_id` now returns 422 instead of
  a 500, report category filters no longer query trades, and OpenAPI was
  regenerated.
- **Imports and statements:** fixed the Dr/Cr parser collision that dropped
  every row, guarded SureImport against re-publishing, refreshed emailed
  statement status and bank mappings, validated mapping types from persisted
  mappings, scoped assistant imports, and synced mappings after programme
  imports.
- **Bank alerts and sync:** cross-channel dedup now uses the parsed bank
  reference; long/grouped masked account numbers parse; failed statement
  attachments surface as mailbox failures; redelivered alerts do not count
  as new imports; post-sync runs once; SnapTrade processing failures clear
  their pending flag.
- **Planning and goals:** savings-rate monthly series matches headline
  semantics; portfolio allocation measures equity against total portfolio
  value including cash; emergency/debt summaries honour `include_in_finances`;
  private linked accounts are hidden from goal, pledge, plan, planning,
  budget and insight surfaces; assistant goal creation is user-scoped; goal
  priority/inflation are editable; custom month-start budgets and partial
  category updates behave correctly.
- **Performance:** the transactions index no longer loads projected recurring
  records just for its empty-state check; the Upcoming frame still loads them.
- **Verification:** full Rails suite **15,078 runs, 95,467 assertions, 0
  failures, 0 errors, 38 skips**; targeted goal/import browser tests **8 runs,
  35 assertions, 0 failures**; full RuboCop **3,413 files, no offenses**;
  Brakeman 0 warnings; ERB lint clean.
