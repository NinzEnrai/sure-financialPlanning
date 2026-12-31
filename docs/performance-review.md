# Performance review: past vs now

Updated: 2026-12-31

This is a before/after record of the optimization passes. All timings are
in-process server measurements from the local test environment, not production
percentiles. Runs were done on isolated test databases; the host was shared, so
small deltas should be treated as directional.

## Bottom line

- **Mobile dashboard:** ~367 ms -> ~173 ms, about **53% faster**. This meets the
  50% target for that surface.
- **Desktop dashboard:** 25-request warm benchmark went from 174.5 ms to 87.0 ms
  median, about **50% faster**; p90 went 203.2 -> 114.9 ms and SQL 72 -> 50.
- **Transactions:** ~399.5 ms -> ~274.8 ms, about **31% faster**; SQL 85.5 -> 81.
- **Bills:** query counts fell 34-42% (overview 85 -> 56, all bills 71 -> 41,
  settings 14 -> 9).
- **Reports:** expensive sections are now deferred; they no longer run on the
  initial response. A clean after-time was not recorded, so no percentage claim.
- **Do not read this as a global 50% app-wide result.** Dashboard targets are met;
  transactions and the rest of the app are not all at 50%.

## Before and after

| Surface / metric | Before | After | Change |
| --- | ---: | ---: | ---: |
| Mobile dashboard (iPhone UA) | ~367 ms | ~173 ms | ~53% faster |
| Desktop dashboard, 25-request warm median | 174.5 ms | 87.0 ms | ~50% faster |
| Desktop dashboard p90 | 203.2 ms | 114.9 ms | ~43% faster |
| Desktop dashboard SQL queries | 72 | 50 | ~31% fewer |
| Desktop dashboard response bytes | 349,620 | 226,506 | ~35% smaller |
| Transactions page average | 399.5 ms | 274.8 ms | ~31% faster |
| Transactions SQL queries | 85.5 | 81.0 | ~5% fewer |
| Sidebar partial (null-cache test) | 32.5 ms | 26.2 ms | ~19% faster |
| Account-group partials | 20.5 ms | 11.3 ms | ~45% faster; 18 -> 9 renders |
| Bills overview SQL queries | 85 | 56 | ~34% fewer |
| All bills SQL queries | 71 | 41 | ~42% fewer |
| Recurring settings SQL queries | 14 | 9 | ~36% fewer |
| Reports initial requests | net-worth metrics + trends/preview queries | deferred to frame requests | not timed after |

Additional dashboard follow-up: after also deferring outflows-donut data and
balance-sheet classification groups, a separate warm run measured 161 -> 96 ms
and a cold run 489 -> 345 ms. Query count stayed 50 by default (the cashflow
sankey already memoizes the same totals); with that section hidden it dropped
50 -> 39. These separate runs show the host variance; the 25-request benchmark
above is the comparable pair.

## What changed

- Removed duplicate account/entry scope queries inside a request.
- Dashboard chart cards load through lazy Turbo frames; their data is built only
  in the section request. Mobile skips the hidden desktop sidebar.
- Account sidebar renders each account-group body once and reuses it in the
  classification and all panels.
- Transactions: Upcoming tab and the filter popover load on demand; the filter
  form still submits with the main search form (17 system tests pass).
- Bills/recurring: eager-loaded recurrence rules and accounts that were queried
  once per row.
- Reports: net-worth, multi-month trends, and preview spending sections are
  deferred into Turbo frames; print remains inline and computes its own data.
- Sidebar cache keys reuse request-memoized share versions and were versioned for
  the template change.

## Tradeoffs / behavior changes

- **JavaScript is required for deferred sections and tabs.** Without Turbo/JS, a
  deferred dashboard/report section shows its loading skeleton; print output is
  still server-rendered inline. Popover filters load when opened.
- **More HTTP requests after first paint.** Dashboard/report frames and the
  transactions Upcoming/filter frame fetch separately. Total server work for
  dashboard + all six frames was lower in the measured sample, but the network
  sees extra requests. First contentful render is faster; complete page still
  waits for frames.
- **Expanded sections and print remain eager** where needed, so collapsed
  sections are the best case; expanded report sections fetch immediately.
- **Transactions filter endpoint** adds a route and a request on first open; the
  main filter form submission behavior was preserved and verified in browser
  system tests.
- **Auto-published AU statements** still skip duplicates and reconcile existing
  entries, but auto-assignment requires a writable bank mapping. The app now
  records the mapping when the owner chooses an account; read-only mappings are
  ignored and cannot fall through to a different account.
- **Statement parser:** single signed Amount and separate Dr/Cr columns are now
  accepted. Zero-row detected tables emit a DebugLogEntry instead of silently
  disappearing. Transaction names in AU statements remain raw UPI narration,
  while amounts, dates, references, balances and duplicate checks are intact.
- **Report preview gating** is still enforced on frame requests; spending-change
  links explicitly navigate full-page so they leave the lazy frame.

## Bugs fixed along the way

- Year-end German due-date test expectation now uses year-aware short formatting.
- AU read-only last-4 mapping no longer falls through to a writable last-3 account.
- Auto-publish checks account write permissions; DocumentImport PDFs stay on the
  AI/document path rather than the offline bank-statement path.
- Offline statement references are preserved in notes.
- Auto-publish handles oversized imports with an error instead of a 500.
- Report preview frames are gated; report category links navigate full page.
- Transaction Upcoming endpoint honors the recurring-transactions-disabled flag.
- Empty lazy dashboard cards remove themselves instead of showing a 404 frame;
  non-lazy keys are rejected by the section endpoint.
- The lazy mobile sidebar keeps the active account for highlighting and cache keys.
- Transaction search keeps active filters before the filter popover opens, and
  Clear filters navigates outside the frame.
- Report section frames match the index's empty/inaccessible visibility rules;
  multi-month and print tests use a six-month period so they pass in January.
- Extended audit fixed API account-permission bypasses, import/parser/bank-alert
  bugs, goal privacy leaks, planning calculation errors and stale trade-category
  paths; see `docs/codebase-review.md`.

## Verification

- Full Rails suite after all changes: **15,078 runs, 95,467 assertions,
  0 failures, 0 errors, 38 skips**.
- Transactions controller tests after the lazy filter popover: **124 runs,
  522 assertions, 0 failures**; transactions system tests: **19 runs**.
- Latest goal/import browser tests: **8 runs, 35 assertions, 0 failures**;
  earlier report/transaction/dashboard browser suite: **37 runs, 157 assertions**.
- RuboCop (3,413 files), ERB lint, Biome, and Brakeman: clean.
- Test cleanup: **1,333 test lines removed** with identical test and assertion
  counts in every refactored scope; see docs/codebase-review.md.

## What remains

- Transactions is still ~31% faster, not 50%; the remaining cost is the
  transaction list/row rendering and filter/search markup.
- Report after-timings need a dedicated production-like benchmark.
- A global app-wide 50% claim needs production APM p50/p95 measurements across
  all main pages; this workspace only has local test-environment samples.
