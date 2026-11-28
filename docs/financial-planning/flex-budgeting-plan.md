# Flex budgeting and emoji category names — implementation plan

Research only: no code, tests, schema or data are changed by this document.
It reads the budget code and a real development budget, and records the
recommendation plus what an in-progress implementation still needs.
Flex budgeting is Monarch-style: **Fixed / Flexible / Non-monthly**, grouped by
*how predictable* spending is, not *what it is for*; the existing 50/30/20
Needs/Wants/Savings split asks a different question, so both coexist and a
category can be Fixed *and* a need.

### Implementation status (observed in the working tree, uncommitted)

A parallel change already adds `app/models/budget/flex_view.rb`,
`app/views/budgets/flex.html.erb`, `BudgetsController#flex`/`#update_flex_bucket`
(route `flex_budget_path`), a "Flex view" link on the Budget page, a
`budget_flex_emoji` name-heuristic helper, and per-user storage in
`users.preferences["budget_flex_buckets"]`. That matches §3's no-migration
route, but the money maths must be fixed before it is trusted: it sums every
`budget_category` (parents *and* subcategories, double counting), omits the
synthetic Uncategorized spend, and defines `left_to_spend` as
`total_budgeted - total_spent` instead of `budget.available_to_spend`. On the
probe data it shows **+$2,615.24 left** while the true figure is **−$115,234.42**:
$120,104 of Uncategorized spend is omitted and ~$2,254 of subcategory spend is
counted twice (e.g. Housing's children appear in Fixed while Housing itself is
Flexible), hiding ~$117,850 and turning a deep overspend into apparent headroom.
It also has no "reset to default" option for an override.

## 1. What exists today

| File | Role |
| --- | --- |
| `app/models/budget.rb` | One row per family/user per month. `budgeted_spending` = total plan, `allocated_spending` = sum of parent allocations, `available_to_allocate` = plan not yet given to a category, `actual_spending` = net expense, `available_to_spend` = plan − actual (the page's "left", can be negative). `budget_category_actual_spending(bc)` = expense minus refunds, floored at 0. |
| `app/models/budget_category.rb` | One row per category per budget. `display_budgeted_spending` (a subcategory with no own limit inherits its parent's); `available_to_spend` is rollover-aware; `BudgetCategory::Group` pairs parents with subcategories. |
| `app/models/budget/rollover_calculator.rb` | Materialises rollover carry. Do not touch: Flex is a read-only lens. |
| `app/models/income_statement.rb` | `expense_totals(period:).category_totals` already include subcategory spending. Transfers, card payments and one-time moves are excluded by `Transaction::BUDGET_EXCLUDED_KINDS` plus `Family#analytics_excluded_kinds`, so they never reach budget totals. |
| `app/models/planning_setting.rb` | Per-family settings: 50/30/20 shares and `category_buckets` (JSONB category id → needs/wants/savings). `bucket_for` prefers the family override then `DEFAULT_BUCKETS` keyed by `Category#default_i18n_key`. |
| `app/models/financial_planning/budget_analyzer.rb` | Builds/scores the 50/30/20 buckets and lists `bucketed_categories` for the picker. |
| `app/controllers/budgets_controller.rb` + `app/views/budgets/show.html.erb` | `show`, `edit`, `update`, `copy_previous`, `picker`; the page has a donut, Budgeted/Actual tabs, an optional available-cash card (preview-gated), then the category list. |
| `app/helpers/budgets_helper.rb` | `budget_has_over_budget?` and `budget_categories_view_state` (over-budget / on-track split). |
| `app/views/budget_categories/_budget_category.html.erb` | One category row: icon in a colour-tinted circle, spent/budgeted, remaining, bar. |

50/30/20 lives on the **Financial Planning page**, not the Budget page:
`app/views/financial_planning/_budget_analyzer.html.erb` and
`_bucket_picker.html.erb`, fed by `FinancialPlanningController#show`. The bucket
picker is the precedent for "move a category": one small form per row with a
`<select>` and `data-controller="auto-submit-form"`, PATCHing `update_bucket`
(`app/javascript/controllers/auto_submit_form_controller.js`). There is **no
budget widget on the dashboard**; the only other summary is
`app/views/plans/_budget_card.html.erb` (Plan hub) plus `app/views/reports/_budget_performance.html.erb`.

Grouping/sorting: the Budget page pairs parents with subcategories
(`BudgetCategory::Group.for`) then splits over-budget/on-track; the edit page
sorts alphabetically; `top_spending_categories` and `bucketed_categories` sort by
spend then name. A custom category (no i18n key) has **no** 50/30/20 bucket and is reported as unassigned.

### Read-only probe (development DB, 1 family, Nov 2026)

- Plan $12,275; allocated $4,375 (15 parents, 7 subcategories); **unallocated
  $7,900**; actual $127,509.42 (**$120,104 Uncategorized**); income $8,797.14;
  `category_buckets` `{}`.
- 7/15 categories have a 50/30/20 bucket; **8 custom categories (Housing, Food &
  Dining, Loan Interest, Miscellaneous…) are unassigned**, so the analyzer shows
  needs at 1472% of income. Flex must not repeat that gap.
- Tie-out verified: Σ parent `display_budgeted_spending` = `allocated_spending`
  ($4,375.00); Σ parent actual + Uncategorized actual = `actual_spending`
  ($127,509.42); `available_to_spend` = −$115,234.42.
- All 22 categories have `lucide_icon: "shapes"`; no emoji support existed.

## 2. Category icons today

`categories.lucide_icon` is a required string (default `"shapes"`) naming a
Lucide SVG; `categories.color` is a required hex. Views render it via the `icon`
helper (`ApplicationHelper#icon`), never `lucide_icon` directly. The form uses
`DS::IconPicker` with `Category.icon_codes`; `suggested_icon(name)` guesses from English keywords. No emoji column, picker or rendering existed.

## 3. Where can a Flex bucket be stored?

| Storage | Family-wide? | Verdict |
| --- | --- | --- |
| `planning_settings.category_buckets` (JSONB) | yes | No — validated to needs/wants/savings; flex values would corrupt the 50/30/20 split. |
| **`users.preferences` JSONB (`budget_flex_buckets`)** | **no, per user** | **Recommended (smallest / no migration)** — a view preference like the dashboard and planning-card layouts; per-user means two members can group the same household budget differently. This is what the in-progress code uses. |
| `families` generic preferences | none exists | No — `families` has only typed booleans; adding a JSONB column is schema churn. |
| `categories.classification_unused` (legacy) | yes | No — dead column; the importer rewrites it to "expense" on restore. |
| Derive from needs/wants/savings | yes | No — categories must move independently; groceries/health are needs but not fixed. |
| `planning_settings.flex_buckets` (new JSONB) | yes | Only if one **shared** grouping is required; costs one additive migration (no backfill) and mirrors the proven `category_buckets` pattern. |

**Smallest route:** store overrides in `users.preferences` (no migration), keyed
by category id with values `fixed`/`flexible`/`non_monthly`. Defaults fill in the
rest so nothing is ever unassigned: match the stable `default_i18n_key` first,
then a name keyword fallback (the in-progress heuristic), then `flexible` —
fixed: mortgage_rent, utilities, insurance, loan_payments, subscriptions, taxes,
fees, services; non_monthly: travel, home_improvement, gifts_and_donations,
savings_and_investments, medical/repairs; everything else flexible.
Uncategorized → flexible, Other Investments → non_monthly. Validate values on
read/write (`FLEX_BUCKET_KEYS.include?`) and resolve a subcategory through its
parent. Add a reset-to-default option like `PlanningSetting::RESET_BUCKET` so a
move is reversible; the in-progress code stores overrides permanently.

## 4. Smallest coherent implementation

### Read model — `app/models/budget/flex_view.rb` (only new logic; already added)

Exposes `groups` (three values with `key`, `budgeted`, `spent`,
`remaining = budgeted - spent`, `items`); `items` (parent categories with a
budget or spending **only** — a parent already includes its subcategories;
budgeted = `display_budgeted_spending`, spent =
`budget_category_actual_spending`, sorted by name); `uncategorized_item` (spent
only, always in Flexible, so money never disappears); `total_budgeted` =
`budget.allocated_spending`; `total_spent` = `budget.actual_spending`;
`left_to_spend` = **`budget.available_to_spend`** (the number the rest of the
page shows — never re-derive it); `unallocated` = `budget.available_to_allocate`.

```
sum(group.budgeted) = budget.allocated_spending
left_to_spend       = sum(group.remaining) + unallocated
                    = budget.available_to_spend        # verified on real data
```

- **Subcategories** must not be summed separately (parent totals already include
  them); show them indented under the parent or skip them, never both rows.
- **Uncategorized** is a spent-only row in Flexible so its $120,104 cannot hide.
- **Rollover** excluded in v1: a row's left can differ from the category card's
  rollover-aware remaining. Footnote it rather than mixing definitions.
- **Income** never appears (expense-only, like the analyzer); Flex needs no income;
  **transfers / card payments / one-time moves** are already excluded.

### Controller, route and view (route/controller already added)

- `config/routes.rb`: member `get :flex` and `patch :flex_bucket` (already added).
- `app/controllers/budgets_controller.rb`: `flex` builds
  `@flex_view = Budget::FlexView.new(@budget, user: Current.user)`;
  `update_flex_bucket` finds the category in `Current.family.categories`
  (rejecting subcategories and other families), validates the bucket, calls
  `Current.user.update_budget_flex_bucket`, and redirects back with a notice —
  add a reset path and `ensure_budget_editable!` (already added) so read-only
  shared viewers cannot change it. Consider preview-gating `flex` too, as the
  available-cash card on `show` already is.
- `app/views/budgets/flex.html.erb` (already added): header, "Left to spend",
  budgeted/spent, three grouped cards, a per-row `<select>` using
  `auto-submit-form`, and `budget_flex_emoji` before the name. It uses
  `privacy-sensitive` and functional tokens; keep it that way (no raw palette
  classes, no CSS changes).
- Fix the three maths gaps in the status note: parent-only rows, include the
  synthetic Uncategorized row, and use `budget.available_to_spend` for the
  headline total. Add an empty state that points at `edit_budget_path` when the
  budget is not initialised (currently only "no categories").

### Coexistence with 50/30/20

Two separate views and two separate assignments: 50/30/20 stays on Financial
Planning; Flex is a second page linked from the Budget page (the in-progress
choice) rather than a third card on the crowded budget page. They answer
different questions and must not auto-derive from each other.

## 5. Emoji before category names

| Option | Cost | Notes |
| --- | --- | --- |
| **Derived emoji (recommended; already added)** | none | `budget_flex_emoji` keyword map in `app/helpers/budgets_helper.rb`, rendered in `aria-hidden` spans. Works for every category immediately. |
| Emoji column on Category | one migration, no backfill | `categories.emoji`; `display_emoji` prefers it; paste-an-emoji input; add a CSV export/import column. Phase 2 if the owner wants to choose. |
| Unicode emoji picker | high | New searchable-grid component, JS and/or a large data file; no budget payoff. Over-engineering. |

Design-system rules: Lucide icons go through `icon`, never raw SVG; functional
colour tokens only. Emoji are text, so they don't violate the SVG rule, but keep
mapping/rendering in the helper (don't sprinkle emoji across templates), keep the
**name as real text** for localization/screen readers, and add no CSS. Apply it
to the Flex rows first; a wider rollout (budget rows, transactions) is v2.
Trade-off: emoji render differently per OS and can't be colour-tinted.

## 6. Exact files to add / change

In the working tree already (uncommitted): `app/models/budget/flex_view.rb`,
`app/views/budgets/flex.html.erb`, `app/controllers/budgets_controller.rb`,
`app/models/user.rb` (per-user bucket prefs), `app/helpers/budgets_helper.rb`
(emoji), `app/views/budgets/show.html.erb` (link), `config/routes.rb`,
`config/locales/views/budgets/en.yml` (flex keys).

Still needed: the maths fixes in §4, a reset-to-default option, a
not-initialised empty state, tests (§7), and a decision on preview gating.
Do **not** touch: `app/models/budget_category.rb`,
`app/models/budget/rollover_calculator.rb`, budget arithmetic, `db/schema.rb`,
API jbuilders or the design-system CSS.

## 7. Tests to write

- `test/models/budget/flex_view_test.rb` (fixtures `families(:dylan_family)`,
  `budgets(:one)`, `EntriesTestHelper#create_transaction`): default bucket for
  built-in and custom categories; an override moves a category; **subcategory
  spend is not double counted**; parent row includes subcategory spend;
  Uncategorized appears in Flexible; `left_to_spend == budget.available_to_spend`;
  over-allocation still ties out; income/transfers absent; uninitialised budget
  renders zero groups.
- `test/models/user_test.rb` (or wherever preferences live): bucket validation,
  override/reset, per-user isolation between members.
- `test/controllers/budgets_controller_test.rb`: `flex` renders; PATCH stores the
  bucket and redirects with the owner param; reset removes the override; invalid
  bucket writes nothing; foreign category rejected; read-only shared viewer gets
  404.
- `test/helpers/budgets_helper_test.rb`: emoji mapping for known names and the
  neutral fallback; name stays plain text.

Run: `cd /root/Sure-FinancialPlanning && set -a && source .env.test && set +a &&
export RAILS_ENV=test && bin/rails test test/models/budget/flex_view_test.rb
test/controllers/budgets_controller_test.rb test/helpers/budgets_helper_test.rb`,
then `bin/rubocop` and `bundle exec erb_lint ./app/**/*.erb`.

## 8. Risks, caveats and over-engineering

- **Money must tie out.** The three fixes in §4 are the difference between a
  trustworthy total and one that hides six figures of spending.
- **Two groupings can confuse** (Fixed vs need): label in plain words and link
  the 50/30/20 card.
- **Per-user grouping** is a view preference, so two members can disagree about
  the same household budget; a shared grouping would need
  `planning_settings.flex_buckets` instead.
- **Rollover discrepancy** — footnote, don't blend definitions.
- **Name-heuristic defaults** are English-only (as `suggested_icon` already is);
  key off `default_i18n_key` first so localized built-ins still match.
- **Data quality, not a bug** — the probe family has $120,104 uncategorised;
  Flex will show Flexible deeply negative, which is the ledger speaking.

Avoid: drag-and-drop between groups (native select is enough), per-month flex
assignments, per-group targets, a join table, an emoji picker library, API
changes, historical Flex reports, or auto-deriving one taxonomy from the other.

## 9. Verification and decisions

Read-only probe (do not call `Budget.find_or_bootstrap` or the rollover
calculator — they write):

```sh
cd /root/Sure-FinancialPlanning
set -a && source .env.local && set +a && export RAILS_ENV=development
bin/rails runner 'b = Family.order(:created_at).first.budgets.order(start_date: :desc).first;
  puts [b.budgeted_spending, b.allocated_spending, b.actual_spending, b.available_to_spend].inspect'
```

Expected: `[12275.0, 4375.0, 127509.42, -115234.42]`; the in-progress Flex page shows **+2,615.24 left** instead — fix before review.

Decision for the owner: **per-user or shared grouping?** Recommended: per-user
(no migration, matches the existing view-preference pattern); trade-off: two
members can see different groups for the same household budget. Shared grouping
costs one migration on `planning_settings`.
