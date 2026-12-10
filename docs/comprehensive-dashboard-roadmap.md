# Comprehensive mobile dashboard and automation roadmap

## Purpose

Turn Sure from a collection of finance pages into a phone-first daily dashboard:
one place to see what needs attention, what is safe to spend, and whether the
automation that feeds the ledger is healthy.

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

## Automation backlog

| Priority | Capability | Why it matters | Dependency |
| --- | --- | --- | --- |
| P0 | AU Bank email alert ingestion | Only automatic path available today | AU alert setting + mailbox |
| P0 | Unified attention inbox | Prevents silent data gaps | Existing alerts/imports |
| P0 | Sync health card | Makes failures visible | Existing jobs |
| P1 | Rule suggestions from history | Fewer manual categorizations | Existing rules engine |
| P1 | Receipt/photo capture | Mobile-first expense entry | OCR + upload flow |
| P1 | Subscription audit | Finds forgotten recurring spend | Recurring detection |
| P1 | Bill due reminders | Prevents late payments | Notification channel |
| P2 | Account Aggregator | True bank API | Regulated FIU/TSP |
| P2 | Shared household dashboard | Family view | Permissions model |
| P2 | Home-screen widgets | Daily glance without opening | Native/widget bridge |

## Delivery phases

### Phase A - attention and health

- Build the unified attention inbox.
- Add sync/import health to the dashboard.
- Add the remaining quick actions.
- Cover with mobile system tests at 320/390/landscape.

### Phase B - today strip

- Add safe-to-spend and next-bill summaries.
- Add a compact goal pace.
- Keep everything below the fold lazy.

### Phase C - automation quality

- Rule suggestions and bulk categorization.
- Receipt capture and subscription audit.
- Notification preferences for bills and failed syncs.

### Phase D - external feeds

- AU email alerts first.
- Account Aggregator only after an FIU/TSP partnership exists.
- Never re-enable SMS on iPhone as an automatic path.

## Success measures

- Dashboard first meaningful content in under 2 seconds on a mid-range phone.
- Zero horizontal page overflow at 320, 360, 390 and 430px, portrait and landscape.
- Every actionable item reachable in one tap from the dashboard.
- Failed bank/import jobs visible within one dashboard visit.
- At least one automatic feed healthy before adding another.
