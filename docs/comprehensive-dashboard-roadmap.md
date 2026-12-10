# Comprehensive mobile dashboard and automation roadmap

## Purpose

Turn Sure from a collection of finance pages into a phone-first daily dashboard:
one place to see what needs attention, what is safe to spend, and whether the
automation that feeds the ledger is healthy.

## Product guardrail: extend Sure, do not invent a new product

This roadmap extends Sure rather than inventing a new product. Every item should
reuse the models, jobs, screens and permissions that already exist.

- No separate companion app, second database or parallel transaction model.
- No new bank integration until an existing feed is healthy and verified.
- No dashboard widget that cannot drill into an existing page.
- New code is justified only when it removes a manual step, prevents silent
  data loss, or makes a failure recoverable.
- If a feature can be delivered as a default, a rule or a saved view, prefer
  that over another settings screen.

The goal is fewer screens and fewer decisions, not a larger product surface.

## What the app already has

- Accounts, transactions, transfers, categories, tags, merchants, rules and auto-matches
- Recurring transactions, bills, upcoming occurrences and allocation matching
- Budgets with per-category limits, rollover, Flex view and starting presets
- Goals, financial planning, net worth, investments, holdings and valuations
- CSV/PDF imports, account statements and a statement vault
- Indian bank email alerts, SMS ingestion (disabled), AU Bank parser and account mappings
- AI assistant, insights and the Plan hub
- PWA manifest, service worker, mobile bottom navigation and safe-area handling

## Mobile principles

1. **Thumb first** - primary actions and navigation stay in the lower half.
2. **One screen, one job** - the dashboard answers "what is my day?"; budgets,
   transactions and wealth remain drill-ins.
3. **44px minimum** - every interactive target, including icon-only controls.
4. **No horizontal page scroll** - wide tables scroll inside their own container.
5. **Fast on a phone** - lazy-load charts below the fold, keep the first screen light.
6. **Honest automation** - show the last successful sync and any failed import,
   never pretend a feed is healthy.

## ADHD-first automation principles

ADHD-friendly is not a visual theme; it is a reduction in decisions, memory
load and recovery cost.

1. **Defaults beat choices.** A sensible default that can be changed later is
   better than a setup question now.
2. **One next action.** The dashboard should show at most one primary action,
   not a wall of equal-priority cards.
3. **Three choices maximum.** Any review card offers three actions: accept,
   snooze, or open details.
4. **Automate the boring path; review only exceptions.** High-confidence
   imports and categorizations should not ask for confirmation.
5. **No shame mechanics.** No red "you failed" states, no streaks that punish
   missed days, no guilt copy. Use neutral "needs a look" language.
6. **Forgiving by design.** Undo, snooze and ignore are first-class actions.
   A mistake should cost one tap, not a cleanup project.
7. **Calm notifications.** At most one daily digest by default; per-event
   notifications are opt-in. Failures are summarized, not streamed.
8. **Visible state.** Show last sync, next sync and what is automatically
   handled, so the user does not have to remember whether it ran.
9. **Time blindness support.** Always show days remaining, next due date and a
   safe-to-spend number; do not require mental date arithmetic.
10. **Set up once.** A short guided setup should enable email/imports, rules,
    budget and reminders; advanced settings stay out of the main path.

## Automation architecture (built from existing pieces)

The existing pipeline is already close to a zero-touch flow:

```text
bank email / CSV / PDF / AA
        ↓
normalize + deduplicate
        ↓
existing rules and auto-match
        ↓
bill / recurring matching
        ↓
budget update
        ↓
only exceptions go to Needs attention
        ↓
one daily digest and one dashboard summary
```

### Zero-touch path

- Bank email sync runs daily.
- A message is parsed once and deduplicated by a stable external id.
- A saved account mapping imports it automatically.
- Existing rules categorize known merchants.
- Bills/recurring transactions match where confidence is high.
- A high-confidence item never asks for confirmation.

### Escape hatch

- Unmatched or low-confidence items appear once in **Needs attention**.
- The card offers **Accept**, **Snooze** and **Open**.
- A failed sync shows a single **Retry** action and the last error summary.
- Nothing is silently dropped; ignored items remain searchable.

### Suggested automation additions

| Addition | User-visible effect | Reuses |
| --- | --- | --- |
| Confidence-scored categorization | Only uncertain items are reviewed | Rules, auto-match |
| Bulk accept suggestions | Clear a queue in one tap | Rules, transactions |
| Auto-budget from history | No blank budget screen | Budget presets, averages |
| Recurring/subscription detection | Surfaces forgotten commitments | Recurring transactions |
| Daily digest | One calm summary instead of pings | Notifications, jobs |
| Sync health card | Failure is visible without digging | Bank alerts, imports |
| Receipt OCR | Mobile capture without typing | Imports, AI extraction |
| "All clear" state | Explicitly shows nothing needs attention | Dashboard |

## ADHD-friendly daily dashboard

The dashboard should answer three questions in order:

1. **Is anything broken?** One automation-health line.
2. **Does anything need me?** One attention card with a count.
3. **What can I safely spend?** One safe-to-spend number.

If the answer to all three is "nothing / all clear / this amount", the screen is
finished. Charts and analysis sit below the fold.

### Dashboard states

- **All clear** - "Nothing needs you. Last sync today at 6:30 AM."
- **Needs a look** - "2 items need a look" with Accept / Snooze / Open.
- **Feed problem** - "Bank email has not synced since Tuesday" with Retry.
- **First run** - one three-step setup card, not an empty chart grid.

## Dashboard shape

### 1. Today strip

- Cash available
- Safe-to-spend this month (budget left, divided by days remaining)
- Next bill due
- Goal pace

Keep it to four compact numbers; tap any one to drill in.

### 2. Needs attention

A single inbox for:

- uncategorized transactions
- failed or unmatched bank alerts
- failed imports
- bills needing confirmation
- recurring suggestions waiting for review

This is the highest-value dashboard card: it turns passive charts into a to-do list.

### 3. Plan

- Budget spent vs target
- Flex groups
- Goal progress
- One action: review or adjust

### 4. Wealth

- Net worth
- Investment return
- FIRE / planning progress

Charts load lazily on mobile and collapse to a summary row by default.

### 5. Automation health

- last bank email check
- last successful import
- unmatched alert count
- next scheduled sync
- a single "Fix" link when something fails

### 6. Quick actions

- Add transaction
- Review uncategorized
- Add bill
- Import statement

The mobile dashboard already has a thumb-reach Add transaction action; the
remaining three belong in the same quick-action row.

## Implemented so far

- Mobile bottom bar reduced to five targets, with a More sheet for Plan, Wealth and Assistant.
- 44px touch targets for navigation, mobile tabs and dashboard section controls.
- Thumb-reach New transaction action on the mobile dashboard.
- PWA shortcuts for Add transaction and Transactions.
- **Needs attention** card on the dashboard for uncategorized transactions,
  bank alerts, failed imports and recurring suggestions.
- Explicit **all-clear** state with a one-line bank-email automation health check.
- Mobile regression coverage at 320px, 390px and landscape.
- Mobile account sidebar loaded on demand instead of rendering twice on every page.
- Mobile user agents skip the desktop sidebar markup entirely.
- Heavy mobile dashboard chart cards load on demand through Turbo frames.
  Measured iPhone dashboard: ~173 ms, about 53% faster than the original baseline.

## Automation backlog

| Priority | Capability | ADHD benefit | Dependency |
| --- | --- | --- | --- |
| P0 | AU Bank email alert ingestion | Removes daily SMS copy/paste | AU alert setting + mailbox |
| P0 | Unified attention inbox | One place to look instead of five pages | Existing alerts/imports |
| P0 | Sync health card | Removes "did it run?" from working memory | Existing jobs |
| P0 | All-clear dashboard state | Gives explicit permission to stop | Existing dashboard data |
| P0 | Confidence-scored auto-categorization | Fewer review decisions | Rules, auto-match |
| P1 | One-tap bulk accept | Clears a queue without a sorting project | Rules, transactions |
| P1 | Daily digest | One calm check-in instead of notifications | Jobs, notifications |
| P1 | Auto-budget from history | No blank budget screen | Budget presets, averages |
| P1 | Recurring/subscription detection | Surfaces forgotten commitments | Recurring transactions |
| P1 | Receipt/photo capture | Capture without typing | OCR + upload flow |
| P1 | Bill due reminders | Offloads date memory | Notification channel |
| P2 | Account Aggregator | True zero-touch feed | Regulated FIU/TSP |
| P2 | Shared household dashboard | Less duplicate coordination | Permissions model |
| P2 | Home-screen widgets | Glance without opening the app | Native/widget bridge |

## Delivery phases

### Phase 0 - reduce decisions first

- Add an explicit **All clear** state.
- Surface one automation-health line.
- Hide advanced controls behind the existing More/settings paths.
- Add one-tap accept for high-confidence suggestions.
- Ship a three-step setup card for email/imports/budget.

This phase is first because it changes the daily experience without waiting for
a new bank feed.

### Phase 1 - attention and health

- Build the unified attention inbox.
- Add sync/import health to the dashboard.
- Add Accept / Snooze / Open to every review card.
- Add the remaining quick actions.
- Cover with mobile system tests at 320/390/landscape.

### Phase 2 - today strip

- Add safe-to-spend and next-bill summaries.
- Add a compact goal pace.
- Keep everything below the fold lazy.
- Add a "why this number" explanation one tap away.

### Phase 3 - automation quality

- Confidence-scored categorization and bulk accept.
- Auto-budget from history.
- Recurring and subscription detection.
- Receipt capture.
- One daily digest; per-event notifications opt-in.

### Phase 4 - external feeds

- AU email alerts first.
- Account Aggregator only after an FIU/TSP partnership exists.
- Never re-enable SMS on iPhone as an automatic path.

## Definition of done for an ADHD-friendly flow

A flow is finished only when all of these are true:

- The default path requires no decision.
- The exception path offers at most three actions.
- Failure is visible, explained in one sentence and recoverable in one tap.
- The user can leave and return without losing state.
- Nothing repeats the same request after it has been accepted or snoozed.
- The dashboard can say "all clear" and mean it.
- A manual entry is never required when the same data already exists.

## What not to build

- A second finance app or a separate dashboard service.
- A parallel transaction model that needs reconciliation.
- A setup wizard with more than three required steps.
- A notification for every transaction or sync event.
- Streaks, guilt copy, or a red badge for a missed day.
- A "manual review" step for high-confidence imports.
- A new bank integration before the current feed is verified.

## Success measures

- Dashboard first meaningful content in under 2 seconds on a mid-range phone.
- Zero horizontal page overflow at 320, 360, 390 and 430px, portrait and landscape.
- Every actionable item reachable in one tap from the dashboard.
- Failed bank/import jobs visible within one dashboard visit.
- At least one automatic feed healthy before adding another.
- **Time to all-clear:** under 30 seconds on a normal day.
- **Decisions per session:** one primary action, never more than three options.
- **Manual entries per week:** trend down as feeds and rules improve.
- **Notifications:** at most one daily digest by default.
- **Recovery:** any failed import or alert can be retried, snoozed or ignored in one tap.
- **No silent gaps:** every failed import has a visible state on the dashboard.
