# Mobile use and AU Bank automation plan

See [the comprehensive dashboard and automation roadmap](comprehensive-dashboard-roadmap.md)
for the ADHD-friendly product direction and delivery phases.

## Current state

- The app is already responsive: a mobile top bar, bottom navigation, safe-area padding, PWA manifest and service worker exist.
- At a 390x844 viewport, the dashboard, transactions, budgets, Plan, reports and bank-alert settings pages do not overflow horizontally.
- Settings tabs and wide report tables scroll inside their own containers rather than widening the page.
- The bottom navigation currently has seven items; several icon targets are narrower than the 44px touch-target guideline.

## Mobile implementation phases

### Phase 1 - guard the current baseline (this change)

- Allow pinch zoom again by removing `maximum-scale=1` from the viewport meta tag.
- Add a system test that opens the six core pages at 390x844 and fails on horizontal page overflow.
- Keep screenshots and the test as the regression baseline for later phases.

### Phase 2 - navigation

- Reduce the bottom bar to five primary destinations: Home, Transactions, Bills, Reports, More.
- Put Plan, Wealth, Assistant and account switching in a "More" sheet.
- Give every bottom-nav item a minimum 44x44 tap area and preserve the active indicator.

### Phase 3 - home and transactions

- Make the dashboard card order mobile-first: cash position, recent transactions, budgets, then charts.
- Keep charts horizontally swipeable but never wider than the page.
- Move transaction filters into a bottom sheet; keep the existing mobile row actions.
- Add a prominent "Add transaction" action within thumb reach.

### Phase 4 - budgets and Plan

- Stack the Flex summary and preset cards; make the preset Apply button full-width.
- Keep the category setup list usable at 320px width; test long category names.

### Phase 5 - PWA polish

- Verify installability from Chrome on Android and "Add to Home Screen" on iOS.
- Add an offline shell for the last-viewed dashboard; never cache sensitive API responses.
- Confirm safe-area behavior on notched devices and in standalone mode.

## AU Small Finance Bank automation

### Option A - email alerts (recommended first)

- The app already has a mailbox importer and a daily sync job. It is enabled by default again.
- If AU Bank sends transaction alerts to email, add the mailbox in Settings -> Bank emails; no new code is required.
- Mailbox sync ignores emails with PDF attachments; use a label containing only transaction alerts.
- Monthly statements can still be parsed manually with **Parse a statement offline** if ever needed.
- Verify with one real alert before relying on it.

### Option B - Account Aggregator (proper bank API)

- India's Account Aggregator framework is the supported way to fetch bank data with consent.
- AU Small Finance Bank must expose the account as a Financial Information Provider; the app needs an AA/FIU partnership or a provider such as Setu/Finvu.
- This is a larger integration: consent flow, callback, encrypted FI data, revocation and audit.
- Do not start this until email has been ruled out; it requires commercial onboarding.

### Anumati specifically

- Anumati (Perfios Account Aggregation Services) is an RBI-licensed AA. Its consumer app lets an individual link accounts and manage consent, but it does not expose those accounts as an API to another app.
- Its partner page asks whether the applicant is regulated by RBI, SEBI, IRDAI or PFRDA. A self-hosted personal finance app is "None", so it cannot become an FIU directly.
- To use Anumati data inside Sure, we need either an FIU partnership with a regulated entity or a technology-service-provider arrangement. That involves company/KYC documents, agreements and production credentials.
- Creating a consumer Anumati account is still useful for checking whether AU Bank appears as a participating FIP, but it is not the integration.

### FIU vs TSP

- An **FIU (Financial Information User)** is the entity that asks an AA for data. It must be regulated by RBI, SEBI, IRDAI or PFRDA; a self-hosted personal app does not qualify.
- A **TSP (Technology Service Provider)** builds the consent and data pipes for an FIU. A TSP cannot consume the data by itself; it still needs a regulated FIU partner.
- Sahamati's onboarding pages describe both roles and the central-registry/certification process. Production access also involves the URCA agreement, fees and audits.
- Practical route for Sure: partner with an existing FIU or a TSP that already has one, then implement the consent callback and FI-data fetch against their sandbox.

### Option C - SMS relay

- iPhone apps and Shortcuts cannot read SMS; the disabled SMS endpoint is not a path to automation on this phone.
- An Android phone or GSM modem with the bank SIM can forward messages, but it changes where bank OTPs arrive.
- Keep the SMS code behind `BANK_ALERTS_SMS_ENABLED=false` unless a second device is introduced.

### Option D - manual fallback

- CSV/PDF statement import remains available for a one-off catch-up.
- Manual entry is the fallback when neither email nor AA is available.

## Acceptance criteria

- Mobile: no horizontal page overflow at 320, 360, 390 and 430px; bottom-nav targets at least 44px; safe-area padding intact.
- Automation: a real AU Bank alert lands in the app unattended, is deduplicated, and appears in the review queue when the account mapping is missing.
