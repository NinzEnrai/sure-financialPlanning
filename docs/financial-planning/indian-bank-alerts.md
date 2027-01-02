# Indian bank transaction alerts — formats, parsing traps and ingestion

**Status:** research document, 28 November 2026.
**Audience:** the owner and whoever builds or maintains the bank-alert importer.
**Scope:** what Indian bank transaction alerts actually look like, the variations a
parser must survive, the fixture set that pins the behaviour, and practical ways to
get the alerts into a self-hosted Rails app without a bank API.

> **Update 2027-01-02:** automatic ingestion of PDF statement attachments from
> the mailbox has been removed (`PROJECT_DETAILS.md` §51). Emails with a PDF
> attachment are skipped. The manual **Parse a statement offline** path and the
> offline AU parser remain for manual statement uploads.

This is a technical document, not financial or legal advice. Sender IDs, email
addresses, charges and alert rules change without notice; everything here should be
re-checked against the household's own phone and inbox before it is trusted. The
fixture set and its mapping live in
[test/fixtures/files/bank_alerts](../../test/fixtures/files/bank_alerts/README.md).

**Confidence labels used below**

| Label | Meaning |
| --- | --- |
| Verified | Seen in a bank's own published page, in a bank's in-app/email wording reproduced by an open-source project tuned to a real inbox, or in TRAI's published header list. |
| Observed | Reported by a maintainer or a public guide from real alerts, but not confirmed by the bank itself. |
| Representative | A realistic reconstruction used for fixtures and examples. The shape is right; the exact wording may differ for this household's accounts. |
| Unverified | A domain or address pattern that is plausible but was not confirmed during this research. Confirm from the owner's inbox before relying on it. |

---

## 0. The short version

1. **Email is the channel to build around, not SMS.** From 1 January 2027 the RBI
   requires banks to send an email alert for **every** electronic banking transaction
   where the customer has given an email address, and instant SMS only for
   transactions above ₹500. Email alerts also carry more detail. See
   [RBI's June 2026 directions](https://www.rbi.org.in/Scripts/NotificationUser.aspx?Id=13543)
   and the [2017 rules they replace](https://www.rbi.org.in/scripts/FS_Notification.aspx?Id=11040).
2. **SMS is already incomplete and is getting thinner.** HDFC has reportedly stopped
   SMS alerts for very small UPI payments, and from 1 January 2027 extends that to UPI
   payments of ₹500 or less while keeping email alerts for all UPI amounts
   ([Economic Times, 28 November 2026](https://economictimes.indiatimes.com/wealth/save/hdfc-bank-upi-sms-alert-changes-from-january-1-2027-bank-wont-send-alerts-for-these-upi-transactions/articleshow/136239659.cms)).
   Other banks use thresholds (ICICI's documented debit alert type covers debits over
   ₹5,000) and per-account opt-ins.
3. **Alerts are opt-in, per account, and often default to fraud/security only.** Typical
   retail customers have SMS on and email off. The email setting is buried under a
   different product name at each bank (InstaAlerts at HDFC, IndusAlerts at IndusInd,
   FedAlerts at Federal Bank). Turning it on, dropping the minimum amount to the lowest
   value, and doing it for every account and card is a one-time setup task with a large
   payoff. See [Numero's Indian bank guide](https://hellonumero.com/bank-email-alerts/india).
4. **Sender IDs are a weak bank signal; the body is the strong one.** One bank uses many
   DLT headers (SBI's published list has hundreds), the operator prefix changes per
   circle, and fintech brands send through their partner bank's header. Detect the bank
   from the body plus sender hints, never from one hard-coded header.
5. **Parsing is mostly about rejecting the wrong number.** The expensive failures are not
   "could not parse" — they are importing a balance, a credit limit, a card-bill payment
   or a second copy of the same transaction as if it were new spending.
6. **The fixture set covers 30 alerts across 21 banks and the main traps.** Each fixture
   has an expected amount, direction, date, last-4 and payee in its
   [README](../../test/fixtures/files/bank_alerts/README.md). They are deliberately
   plain text so a parser can be tested without a mail server.

The eight variations that matter most are collected in
[section 6](#6-the-eight-most-important-variations-the-parser-must-handle).

---

## 1. How Indian bank alerts reach the owner

### 1.1 SMS

Every commercial SMS in India is sent through a telecom operator's **DLT** platform
(Distributed Ledger Technology, TRAI's sender-and-template registration system). What
arrives on the phone has three parts:

- a two-letter operator/route prefix that changes with the network and circle (VM-,
  AX-, JD-, and so on);
- a six-character registered header, which is the part that identifies the sender
  (for example `HDFCBK`);
- a one-letter category suffix added in 2025: `-T` transactional (OTPs and bank alerts),
  `-S` service, `-P` promotional, `-G` government.

So the same bank can appear as `VM-HDFCBK-T` one day and `AX-HDFCBK-T` the next. This is
explained in [TRAI's published header materials](https://trai.gov.in/node/7411) and in
[this anatomy explainer](https://laguresearchlabs.com/blog/indian-sms-sender-ids-trai-headers).
In practice, bank transaction alerts are commonly seen with the `-S` suffix as well,
which is one more reason not to treat the suffix or prefix as meaningful for parsing.

Characteristics that matter for an importer:

- **Short.** A single SMS is about 160 characters and alerts are often written to fit one
  part. Longer alerts are split into concatenated parts, and some handsets or gateways
  deliver only the first part.
- **No structured fields.** There is prose: "debited from", "Avl Bal", "Ref No".
- **Near-instant.** SMS is usually delivered within seconds of the transaction.
- **Not guaranteed complete.** Banks use thresholds, per-account subscriptions and
  product-specific settings. A transaction can happen without any SMS.
- **Charged or free depends on the bank and the alert type.** HDFC, for example, charges
  15 paise + GST per subscription InstaAlert SMS (revised 1 May 2026) while mandatory
  alerts stay free ([HDFC InstaAlerts page](https://www.hdfc.bank.in/ways-to-bank/digital-banking/phone-banking/instaalerts)).
  ICICI has charged 15 paise per SMS on the alerts facility for savings accounts since
  October 2023 ([Numero's ICICI guide](https://hellonumero.com/bank-email-alerts/icici-bank)).
- **Legally mandated, with a floor.** The RBI's 2017 customer-protection circular required
  banks to ask customers to register for SMS alerts and to send them mandatorily, with
  email alerts "wherever registered"
  ([RBI, 6 July 2017](https://www.rbi.org.in/scripts/FS_Notification.aspx?Id=11040)). The
  2026 directions tighten and extend that: instant SMS for all electronic transactions
  above ₹500, email for all of them where an address exists (see 1.4).

### 1.2 Email

Email alerts are richer: they usually state the account or card, amount, date and time,
channel (UPI, NEFT, IMPS, card, ATM, NACH), counterparty, reference and balance, often
inside an HTML template with a bank logo and tracking pixels.

Characteristics that matter:

- **HTML-heavy.** Tables, inline styles, remote images, tracking pixels, unsubscribe
  links, legal footers. Some banks send multipart (plain + HTML); many send HTML only.
- **Delivered minutes to hours after the event**, occasionally the next day. The RBI's
  new rules require banks to record the date and time each alert was delivered
  ([RBI 2026 directions, para 76H](https://www.rbi.org.in/Scripts/NotificationUser.aspx?Id=13543)),
  which is a useful reminder that delivery is not necessarily instant.
- **Filtered.** Bank alerts routinely land in Gmail's Promotions or Updates tabs, or in
  spam, especially before the sender is added to contacts.
- **Opt-in and bank-specific.** Retail email alerts are self-serve at some banks (HDFC,
  Axis, Kotak, IndusInd, IDFC FIRST, RBL), available on request at others (ICICI, YES,
  Federal, PNB, Bank of Baroda, Canara, Union), and at SBI the dependable email is the
  e-statement rather than a per-transaction alert. This bank-by-bank labelling comes from
  [Numero's guide, reviewed 20 October 2026](https://hellonumero.com/bank-email-alerts/india).
- **The gap is closing by law.** From 1 January 2027, every commercial bank, small
  finance bank, payments bank, local area bank, regional rural bank and co-operative bank
  has directions requiring email alerts for all electronic transactions where an email
  address is registered (see 1.4). That makes email the only channel with a realistic
  path to completeness.

### 1.3 Push notifications and app inboxes

The bank's app shows the cleanest version of the alert, but a self-hosted app cannot read
another app's push notifications without device-side work. Treat push as a user-facing
convenience, not an ingestion channel. The practical machine-readable channels are email
(IMAP or API) and SMS (a phone relay or an SMS gateway).

### 1.4 The regulatory timeline that changes the design

| Date | Rule | Effect on ingestion |
| --- | --- | --- |
| 6 July 2017 | [RBI customer-protection circular](https://www.rbi.org.in/scripts/FS_Notification.aspx?Id=11040): banks must ask customers to register for SMS alerts; SMS alerts mandatory, email alerts where registered | SMS is the baseline channel; email optional and patchy |
| 24 June 2026 | [RBI (Commercial Banks – Responsible Business Conduct) Third Amendment Directions, 2026](https://www.rbi.org.in/Scripts/NotificationUser.aspx?Id=13543), paras 76C–76H. Same-day directions for small finance banks (RBI/2026-27/168), payments banks (169), local area banks (170), RRBs (171) and co-operative banks (172–173) | From 1 January 2027: mandatory instant SMS for electronic transactions **above ₹500**; banks may SMS below that at their own policy; **email alerts for all electronic transactions where an email address is provided**; alerts must contain account/card, amount, date, time, channel and beneficiary; delivery time must be recorded |
| 15 March 2024 | [RBI restrictions on Paytm Payments Bank](https://www.rbi.org.in/commonman/english/Scripts/FAQs.aspx?Id=3573): no new deposits or credits after this date | Paytm Payments Bank alerts are mostly historical |
| 24 April 2026 | [RBI cancels Paytm Payments Bank's licence](https://www.rbi.org.in/Scripts/BS_PressReleaseDisplay.aspx?prid=62621) | Do not build new parsing for it; keep the parser tolerant |
| March 2026 | Fi Money discontinues banking services on its app; savings accounts remain with Federal Bank ([TechCrunch](https://techcrunch.com/2026/03/11/india-neobank-fi-winds-down-banking-services-on-its-platform/)) | Fi alerts stop; accounts are Federal Bank accounts now |
| 1 January 2027 | Email-alert duty begins | Email becomes the primary channel; SMS is the fallback for larger transactions |

**The practical conclusion:** build the email path first, keep SMS as a second source,
and treat "no alert" as "unknown", never as "no transaction".

---

## 2. The envelope: sender IDs and sender addresses

### 2.1 SMS sender headers published by TRAI

The table below lists the headers TRAI has published for each bank, from its
[compiled SMS header list](https://trai.gov.in/node/7411) (the published file is dated
16 June 2020 and the page was refreshed in 2024). Headers are added continuously, so this
is a starting point, not a complete 2026 inventory. Long lists are abbreviated; "and N
more" means the published list contains further headers for the same bank.

| Bank | Published SMS headers (examples) | Notes |
| --- | --- | --- |
| HDFC Bank | `HDFCBK`, `HDFCBN`, `HDFCCC`, `HDFCRD`, `HDFCDC`, `HDFCAL`, `HDFCBA`, `HDFCFD`, `HDFCGC`, `HDFCHI`, `HDFCHL`, `HDFCIT`, `HDFCLI`, `HDFCPL`, `HDFCSD`, `HDFCSE`, `HDFCUN`, `DPCSDX`, `PAYZAP`, `HRHDFC` and more | Card, account, PayZapp and internal use all have separate headers. |
| ICICI Bank | `ICICIB`, `ICICBK`, `ICIBNK`, `ICBANK`, `ICICIH`, `ICICIK`, `ICICIL`, `ICICTC`, `ICIEMP`, `ICIOTP`, `ISECLD`, `ISRVCE`, plus numeric headers | Numeric headers (for example `142421`) also appear. |
| State Bank of India | `SBIBNK`, `SBICMP`, `SBIPSG`, `ATMSBI`, `SBIUPI`, `SBYONO`, `SBIINB`, `SBINB`, `SBIOTP`, `SBIPAY`, `SBIATM`, `CBSSBI`, `SBISMS` and hundreds more | SBI is the extreme case: every branch, product and internal team has headers. Body text is the only reliable bank/account signal. |
| Axis Bank | `AXISBK`, `AXISB`, `AXISHR`, `AXISIN`, `AXISMR`, `AXISPR`, `AXISSR`, `AXSFI`, `AXSFIN`, `SMGPAY` | Axis's own page says it now sends service SMS from `AXSBKS` and transaction alerts from `AXSBKT` ([Axis genuine-communication page](https://application.axis.bank.in/webforms/axis-support/Blogs/identify_genuine.aspx)); both generations exist. |
| Kotak Mahindra Bank | `KOTAKB`, `KOTAKP`, `KBANKT`, plus numeric headers | `KOTAKB` is the common transaction header. |
| IDFC FIRST Bank | `IDFCBK`, `IDFCFB`, `IDFCZ`, `IDFCCM`, `IDFCIT`, `IDFCTS` | Numeric headers also published. |
| YES Bank | `YESBNK`, `YESBCC`, `YESBCM`, `YESPAY` | Card and account products differ. |
| Canara Bank | `CANBNK`, `CAANBK`, `CANRRB`, `CANRWD` | |
| Punjab National Bank | `PNBSMS`, `PNBCCD`, `PNBCRD`, `PNBHRD`, `PNBJNK`, `PNBLKO`, `PNBMKT`, `PNBOTP`, `PNBRTS`, `PNBDBD`, `PNBTBD` | Product/region-specific. |
| Bank of Baroda | `BOBBNK`, `BOBSMS`, `BOBMSG`, `BOBTXN`, `BOBUPI`, `BOBUPG`, `BOBOTP`, `BOBCMS`, `BOBCRM`, `BOBSCE` | |
| Union Bank of India | `UNIONB` (plus numeric headers) | One main transactional header. |
| IndusInd Bank | `INDUSB`, `INDUSA` (plus numeric headers) | IndusAlerts branding. |
| Federal Bank | `FEDBNK`, `FEDADV`, `FEDOTP` (plus numeric headers) | Also carries Jupiter and Fi account alerts, because Federal Bank hosts those accounts. |
| RBL Bank | `RBLBNK`, `RBLCRD`, `RBLCCC`, `RBLBBB`, `RBLHRD`, `RBLINF` (plus numeric headers) | Numeric headers are common. |
| AU Small Finance Bank | `AUBANK`, `AUBMSG`, `AUBSMS`, `AUDOST`, `AUITSM` | |
| HSBC India | `HSBCIN`, `HSBCBK`, `HSBCIM`, `HSBCEX` | |
| Standard Chartered India | `SCBANK`, `FROMSC` | |
| DBS Bank India | `DBSBNK` | One header in the published list. |
| Jupiter | No bank header of its own | Savings accounts are hosted by Federal Bank, so bank alerts arrive from `FEDBNK`; the Jupiter app sends its own emails/notifications from the jupiter.money domain. |
| Fi Money | No bank header of its own | Federal Bank account; app-based banking discontinued in March 2026. |
| Paytm Payments Bank | `PAYTMB` | Licence cancelled April 2026; historical alerts only. |

**How to use this table:** never match a single header. Treat a header as one weak hint,
combine it with a bank-name string in the body, and let the account mapping resolve the
rest. A parser that only accepts `HDFCBK` will silently ignore `HDFCBN`, `HDFCCC` and the
next header the bank registers.

### 2.2 Email sender addresses

Unlike SMS headers, email sender addresses are not published as a single registry. The
table below separates what was **verified** during this research from what is merely the
bank's likely domain. For ingestion, allow the **domain** and verify authentication
(SPF/DKIM/DMARC), rather than allow-listing one local part.

| Bank | Sender address(es) observed/verified | Domain to allow | Confidence |
| --- | --- | --- | --- |
| HDFC Bank | `alerts@hdfcbank.net`, `alerts@hdfcbank.bank.in`, `nachautoemailer@hdfcbank.bank.in` (NACH auto-debit) | `hdfcbank.net`, `hdfcbank.bank.in` | Verified: reproduced from a real-inbox-tuned parser ([monthly-expense-tracker](https://github.com/AryanRawat2001/monthly-expense-tracker)) and [second project](https://github.com/narendran-kannan/expense_tracker). One public phishing guide claims HDFC only uses `@hdfcbank.com`; that claim does not match observed alerts, which is exactly why the From header must be confirmed per mailbox. |
| ICICI Bank | `credit_cards@icici.bank.in` (credit cards); marketing from `custcomm` addresses | `icici.bank.in`, `icicibank.com` | Verified for cards (same real-inbox project). ICICI documents email alert delivery for NRI customers; per-transaction email for resident savings accounts is not clearly documented, so confirm per account. |
| State Bank of India | Any `@sbi.co.in` address (the official domain); a commonly seen local part is `onlinesbi@sbi.co.in` | `sbi.co.in` | Verified domain rule from [SBI phishing guidance](https://www.phishguard.co.in/guides/sbi-phishing); the exact local part is Representative and should be confirmed from the inbox. SBI's dependable email is the e-statement. |
| Axis Bank | `alerts@axis.bank.in` (transactions), `cc.statements@axis.bank.in` (card statements); promo from `info@digital.axisbankmail.bank.in` | `axis.bank.in` (official domain) | Verified on Axis's own [genuine-communication page](https://application.axis.bank.in/webforms/axis-support/Blogs/identify_genuine.aspx). Do not allow the promo domain. |
| Kotak Mahindra Bank | Likely `alerts@kotak.com` / `alerts@kotak.bank.in` | `kotak.com`, `kotak.bank.in` | Unverified local part; the bank's official domain and email-alert subscription are documented. |
| IDFC FIRST Bank | `noreply@idfcfirstbank.com` | `idfcfirstbank.com` | Verified: reproduced in [this project](https://github.com/narendran-kannan/expense_tracker). |
| YES Bank | Likely `alerts@yesbank.in` / `yes.bank.in` | `yesbank.in`, `yes.bank.in` | Unverified local part; email alerts are available on request. |
| Canara Bank | Likely `alerts@canarabank.com` / `canarabank.bank.in` | `canarabank.com`, `canarabank.bank.in` | Unverified; email via request. |
| Punjab National Bank | Likely `alerts@pnb.co.in` / `pnb.bank.in` | `pnb.co.in`, `pnb.bank.in` | Unverified; email via request. |
| Bank of Baroda | Likely `alerts@bankofbaroda.com` / `bankofbaroda.bank.in` | `bankofbaroda.com`, `bankofbaroda.bank.in` | Unverified; email via request. |
| Union Bank of India | Likely `alerts@unionbankofindia.co.in` / `unionbankofindia.bank.in` | `unionbankofindia.co.in`, `unionbankofindia.bank.in` | Unverified; email via request. |
| IndusInd Bank | Likely `alerts@indusind.com` | `indusind.com` | Unverified local part; IndusAlerts email is self-serve per the setup guide. |
| Federal Bank | Likely `alerts@federalbank.co.in` / `federal.bank.in` | `federalbank.co.in`, `federal.bank.in` | Unverified local part; FedAlerts email exists on request. Also carries Jupiter/Fi. |
| RBL Bank | Likely `alerts@rblbank.com` | `rblbank.com` | Unverified local part; email alerts self-serve. |
| AU Small Finance Bank | `cbsalerts@au.bank.in` (transaction debit alerts) | `au.bank.in` | Verified from the owner's inbox on 2026-12-29; real alerts use short date, `AU A/C X2996` and `UPI/DR/<ref>/<merchant>`. |
| HSBC India | `hsbc@mail.hsbc.co.in` (card transactions); statements from `creditcardstatement@mail.hsbc.co.in` | `mail.hsbc.co.in` | Verified: real-inbox-tuned parser. Ignore the statement sender for per-transaction alerts. |
| Standard Chartered India | Likely `alerts@sc.com` | `sc.com` | Unverified local part. |
| DBS Bank India | Likely `alerts@dbs.com` / `dbs.co.in` | `dbs.com` (India site lives under dbs.com/in) | Unverified. |
| Jupiter | `noreply@jupiter.money` / `alerts@jupiter.money` (app notifications); bank alerts from the partner bank's domain | `jupiter.money` plus the partner bank domain | Unverified; Jupiter's savings account is hosted by Federal Bank ([Jupiter](https://jupiter.money/savings-account/)). |
| Fi Money | Likely `alerts@fi.money` / `no-reply@fi.money` (historical) | `fi.money` | Unverified; banking services on the Fi app were discontinued in March 2026. |
| Paytm Payments Bank | Likely `alerts@paytmpaymentsbank.com` (historical) | `paytmpaymentsbank.com` | Unverified; licence cancelled April 2026. |

**Two rules that matter more than the table.**

1. **Confirm the sender from the household's own inbox.** Only the owner's mailbox knows
   which address the bank actually uses for their account. Gmail's *Show original* shows
   the real `From`, `Return-Path`, and the SPF/DKIM/DMARC results; that is the source of
   truth, and it also catches a phishing email before it is parsed as a transaction.
2. **Allow the domain, not one address.** Banks add senders (statements, NACH, cards,
   alerts) and retire old ones. A filter on `hdfcbank.net OR hdfcbank.bank.in` keeps
   working through a sender rename; a filter on `alerts@hdfcbank.net` alone does not.

### 2.3 Checking a sender in 30 seconds

- **Email (Gmail):** open the message, use the three-dot menu and choose *Show original*.
  Check `From`, `Return-Path` and the SPF/DKIM/DMARC lines. If the display name says
  "HDFC Bank" but the domain is not one of the bank's domains, it is phishing; do not
  parse it.
- **SMS:** long-press the message and open *Details* / *Info*. The sender is the header,
  not a phone number. Compare it with the TRAI list above. A bank alert from an ordinary
  ten-digit mobile number is almost certainly a scam.
- **Bank pages:** several banks publish their own genuine-communication page (Axis does;
  see the link above). Use it to confirm headers and domains for the owner's bank.

### 2.4 Treat every alert as untrusted input

An alert is an email or SMS from outside the app. It can contain links, tracking pixels,
HTML, misleading display names and text engineered to look like an instruction. Practical
rules for the importer:

- never open links or attachments from an alert, and never render untrusted HTML in the
  app;
- parse text only, after stripping HTML tags and entities;
- verify the sender domain before trusting the body, and keep the raw alert for audit;
- if an LLM is ever used to parse or classify an alert, treat the alert body as data, not
  instructions, and verify every extracted amount against the raw text (prompt injection
  is a real risk with email);
- store the minimum personal data needed; alerts contain account suffixes, balances and
  merchant names.

---

## 3. The grammar of an alert

Nearly every Indian bank transaction alert contains some subset of the fields below. The
wording moves; the field does not.

| Field | Typical forms | Why it is tricky |
| --- | --- | --- |
| Amount | `Rs.1,500.00`, `Rs 1500`, `INR 1,500`, `₹1,500.00`, `Rs:100.00` | Currency token varies, decimals are optional, and the number may use Indian grouping. |
| Direction | `debited`, `withdrawn`, `spent`, `paid`, `sent`, `credited`, `deposited`, `received`, `refund` | Expressed as a verb, not a sign; some alerts contain both a debit and a credit verb. |
| Date | `12-11-26`, `12/11/2026`, `12-Nov-2026`, `Nov 12, 2026`, `1/11/2026` | Day-first is the Indian convention; two-digit years are common; some alerts omit the date. |
| Time | `20:10:11`, `18:28:02 IST`, `14:15:53` | Rarely needed for accounting, but useful for ordering same-day transactions. |
| Account/card | `A/c XX1234`, `a/c **4321`, `account ending 1234`, `XXXX1234`, `card 5678`, `4001 XXXX XXXX 6002` | Masks vary, some show only three digits, some hide the account entirely, and card numbers can hide the real last-4 in the final group. |
| Counterparty | `VPA swiggy@ybl (SWIGGY)`, `to AMAZON`, `at BLINKIT`, `from NEFT`, `by Mob Bk` | Sometimes a VPA, sometimes a merchant, sometimes a person, sometimes absent. |
| Channel/type | `UPI`, `NEFT`, `IMPS`, `RTGS`, `ATM`, `POS`, `NACH`, `Mob Bk`, `card` | Explains the reference format and whether a transfer should be paired. |
| Reference | `UPI Ref No 6152...`, `RRN`, `UTR`, `UMRN`, `Ref No`, `Auth code` | Not always present; sometimes several numbers compete to be the reference. |
| Balance | `Avl Bal Rs.24,500.75`, `New Bal`, `Total Avail. Bal`, `Bal INR 7,500` | Often larger than the amount and easy to mistake for it. |
| Available limit | `Avl Lmt INR 78,500`, `Available Credit Limit INR 2,58,712.00` | A credit-card limit is not a balance and definitely not the transaction amount. |

**The parser's contract:** extract `direction`, `amount`, `occurred_on`, `account_last4`,
`payee`, `reference`, `balance_after`, `currency` — and raise/refuse when direction or
amount is missing. A "failed" alert shown to the owner is far better than a wrong
transaction silently added to the ledger.

---

## 4. Bank-by-bank catalogue

The templates below are **representative reconstructions** built from public sources and
existing parsers, with fake account numbers and names. They are here to show the shape of
each bank's wording, not to be matched literally. Where a bank uses several generations
of wording, the catalogue gives the ones most likely to arrive today and says so. The
matching fixtures are named in each section.

### 4.1 HDFC Bank

**SMS headers:** `HDFCBK`, `HDFCBN`, `HDFCCC`, `HDFCRD` and more (see 2.1).
**Email:** `alerts@hdfcbank.net`, `alerts@hdfcbank.bank.in`; NACH auto-debits from
`nachautoemailer@hdfcbank.bank.in`.

Debit (UPI, current wording):

```
Rs.1,500.00 debited from a/c **4321 on 12-11-26 to VPA swiggy@ybl (SWIGGY) UPI Ref No
615223456789. Avl Bal Rs.24,500.75. HDFC Bank
```

Debit (card, two wordings):

```
Rs.2,499.00 is debited from your HDFC Bank Credit Card ending 1234 towards
PYU*BIGTREE ENTERTAINMENT on 11 Nov, 2026 at 20:10:11.

Thank you for using your HDFC Bank Credit Card ending in 4242. You made a transaction
of Rs. 295.00 at RAZ*Swiggy on 11-07-2026 20:07:07. Authorization code: 014658
```

Credit:

```
Rs.1,25,000.00 deposited to a/c **4321 on 01-11-26. Info: SALARY-ACME TECHNOLOGIES
PVT LTD. Avl Bal Rs.1,49,500.75. HDFC Bank
```

**Quirks:** several live wordings ("has been debited", "is debited", "account ending",
"towards VPA", "We noticed a transaction"); gateway prefixes `PYU*`, `RAZ*` and
`PAYTM*`; RuPay-card UPI alerts can arrive as a table with no "ending"; NetBanking
card-bill payments read "from A/c ****9999 to ICICI BANK CREDIT CARD"; NACH alerts carry
a UMRN. Fixtures: 01–06.

### 4.2 ICICI Bank

**SMS headers:** `ICICIB`, `ICICBK`, `ICIBNK`, `ICBANK`, `ICICTC`, `ICICIK` and more.
**Email:** `credit_cards@icici.bank.in` for cards; savings email is via request, so do not
assume it is on.

Debit (savings/UPI):

```
ICICI Bank Acct XX1234 debited for Rs 200.00 on 20-Jun-2026 on Swiggy.
Avl Bal Rs.8,000.00. UPI:123456789012
```

Debit (card email):

```
Your ICICI Bank Credit Card XX5678 has been used for a transaction of INR 634.00 on
May 15, 2026 at 10:06:48. Info: AMAZON PAY IN E COMMERCE. The Available Credit Limit on
your card is INR 2,58,712.00.
```

Credit:

```
Acct XX1234 is credited with Rs 10,000.00 by NEFT. Available Balance is Rs. 15,000.00
ICICI Bank
```

**Quirks:** "debited for" and "debited with" both occur; one SMS can describe two accounts
(`Acct XX1234 debited ... & Acct XX5678 credited`); card-bill "payment received" messages
carry a masked card number whose **last** group is the real last-4; several alert types
are threshold-based (the documented debit alert covers debits over ₹5,000) and email for
residents is not guaranteed. Fixtures: 07–09.

### 4.3 State Bank of India

**SMS headers:** `SBIBNK`, `SBICMP`, `SBIPSG`, `ATMSBI`, `SBIUPI`, `SBYONO`, `SBIINB`,
`SBIOTP` and hundreds more.
**Email:** only `@sbi.co.in` is official; per-transaction email is not the norm, so the
e-statement is the dependable email.

Debit (UPI):

```
Your a/c XXXX1234 is debited by Rs.500.00 on 20/11/26 transfer to VPA merchant@upi
Ref No 123456789012. Avl Bal Rs.9,500.00 -SBI
```

Credit (NEFT, email):

```
Your A/c XXXXXXXX4321 is credited by Rs.2,50,000.00 on 16/11/26 (NEFT Ref No
123456789012) transfer from ACME TECHNOLOGIES PVT LTD.

Avl Bal Rs.3,72,500.75 -SBI
```

**Quirks:** "is debited by" / "has been debited from"; masks range from `XXXX1234` to
`XXXXXXXX4321`; the `-SBI` footer is part of many alerts; NEFT/RTGS alerts sometimes add
branch, IFSC and counterparty account details; the same body can be sent by SMS and email.
Fixtures: 10–11.

### 4.4 Axis Bank

**SMS headers:** Axis publishes `AXSBKS` (service) and `AXSBKT` (transaction) on its
[genuine-communication page](https://application.axis.bank.in/webforms/axis-support/Blogs/identify_genuine.aspx);
TRAI's list also carries `AXISBK`, `AXISB` and others.
**Email:** `alerts@axis.bank.in` (transactions), `cc.statements@axis.bank.in` (statements);
promo mail comes from `digital.axisbankmail.bank.in`.

Debit (SMS):

```
INR 1,500.00 debited from Axis Bank A/c XX1234 on 06-11-2026. Info: UPI-Amazon.
Avl Bal: INR 8,500.00
```

Debit (card email, HTML table flattened):

```
Transaction Amount: INR 730   Merchant Name: BLINKIT   Axis Bank Credit Card No. XX4321
Date & Time: 29-05-2026, 14:15:53 IST
```

Credit:

```
INR 5,000.00 credited to Axis Bank A/c XX1234 on 20-06-2026. Info: NEFT-Transfer.
Avl Bal: INR 13,500.00
```

**Quirks:** two generations of sender IDs; HTML table bodies whose labels carry the
meaning; the subject line often repeats the amount and card; marketing footers can contain
the word "credited" (cashback), which must not flip the direction. Fixtures: 12–13.

### 4.5 Kotak Mahindra Bank

**SMS headers:** `KOTAKB`, `KOTAKP`, `KBANKT` and numeric headers.
**Email:** self-serve email-and-SMS alert subscription; the exact sender address was not
verified (see 2.2).

Debit:

```
Sent Rs.800.00 from Kotak Bank AC XX1234 to swiggy@upi on 09-11-2026.
Avl Bal: Rs.9,200.00
```

Credit:

```
Received Rs.2,000.00 in your Kotak Bank AC XX1234 from john@okhdfc on 09-11-2026.
Avl Bal: Rs.11,200.00
```

**Quirks:** "Sent ... to" and "Received ... from" instead of debited/credited; `AC` rather
than `A/c`. Fixture: 14.

### 4.6 IDFC FIRST Bank

**SMS headers:** `IDFCBK`, `IDFCFB`, `IDFCZ`, `IDFCCM`, `IDFCIT`, `IDFCTS`.
**Email:** `noreply@idfcfirstbank.com` (verified).

Debit (SMS):

```
Your A/C XXXXXXXXXXX is debited by INR 68.00 on 06/08/25 17:36. New Bal :INR 9500.00
```

Debit (debit-card email):

```
You have spent Rs. 849.00 at ZOMATO using your IDFC FIRST Bank Debit Card ending 5678
on 15-Mar-2026.
```

Credit:

```
Your A/C XXXXXXXXXXX is credited by INR 5000.00 on 06/08/25 17:36. New Bal :INR 14500.00
```

**Quirks:** the account can be fully masked (no usable last-4); "New Bal" replaces
"Avl Bal"; `dd/MM/yy` dates are ambiguous at first glance; the card email uses "spent at".
Fixtures: 15 and the format notes in 5.3/5.7.

### 4.7 YES Bank

**SMS headers:** `YESBNK`, `YESBCC`, `YESBCM`, `YESPAY`.
**Email:** available on request; exact sender not verified.

Debit (credit card, distinctive wording):

```
INR 2,000.00 spent on YES BANK Card 5678 @UPI_SWIGGY 21-11-2026 19:45.
Avl Lmt INR 78,500.00
```

Debit/credit (savings, representative):

```
Your YES BANK A/c XX1234 is credited with INR 5,000.00 on 21-11-2026.
Avl Bal INR 45,000.00
```

**Quirks:** the card format puts the merchant after `@UPI_` and gives an **available
limit**, not a balance. Fixture: 16.

### 4.8 Canara Bank

**SMS headers:** `CANBNK`, `CAANBK`, `CANRRB`, `CANRWD`.
**Email:** via request.

Debit (representative):

```
Rs.500.00 debited from your a/c 1234 on 05-11-2026 to UPI merchant@okaxis.
Ref no 123456789012. Avl bal Rs.9,500.00 -Canara Bank
```

Credit (RTGS, real long form):

```
An amount of INR 13,30,614.75 has been credited to XXXX6785 on 27/11/2026 towards RTGS
by Sender AXIS MUTUAL FUND REDEMPTION PO, IFSC UTIB0000004, Sender A/c XXXX9108, AXIS
BANK, MUMBAI BRANCH, UTR UTIBR72026112700011461, Total Avail. Bal INR 2679815.88-
Canara Bank
```

**Quirks:** RTGS/NEFT alerts are very long and contain several numbers that are not the
amount (IFSC, sender account, UTR); lakh-grouped figures; the account suffix may be the
only four digits shown. Fixture: 17.

### 4.9 Punjab National Bank

**SMS headers:** `PNBSMS`, `PNBCCD`, `PNBCRD`, `PNBOTP`, `PNBDBD` and more.
**Email:** via request.

Debit:

```
Your a/c no XX0340 is debited for Rs 7519 on 03-Nov-2026. Avl Bal: Rs 42,481.00 -PNB
```

Credit:

```
Rs.10,000.00 has been credited to your A/c XX0340 on 03-Nov-2026.
Avl Bal: Rs 52,481.00 -PNB
```

**Quirks:** "debited for" with no merchant; integer amounts without paise; `dd-MMM-yyyy`.
Fixture: 18.

### 4.10 Bank of Baroda

**SMS headers:** `BOBBNK`, `BOBSMS`, `BOBTXN`, `BOBUPI`, `BOBUPG` and more.
**Email:** via request.

Debit:

```
Rs.1,500.00 debited from your Bank of Baroda A/c XX1234 on 05-11-2026 to VPA
merchant@okbob. Ref 123456789012. Avl Bal Rs.45,000.00
```

Credit:

```
Your A/c XX1234 is credited with INR 5,000.00 on 05-Nov-2026 by NEFT.
Avl Bal: INR 9,700.00 -Bank of Baroda
```

**Quirks:** "credited with ... by NEFT" without a counterparty; several headers. Fixture: 19.

### 4.11 Union Bank of India

**SMS header:** `UNIONB` (plus numeric headers).
**Email:** via request.

Debit:

```
A/c *1234 Debited for Rs:100.00 on 08-11-2026 18:28:02 by Mob Bk ref no 123456789000
Avl Bal Rs:9,900.00
```

Credit:

```
A/c *1234 Credited for Rs:5,000.00 on 08-11-2026 by NEFT ref no 987654321.
Avl Bal Rs:14,900.00
```

**Quirks:** `Rs:` with a colon; `A/c *1234`; time in the body; "by Mob Bk" is a channel,
not a payee. Fixture: 20.

### 4.12 IndusInd Bank

**SMS headers:** `INDUSB`, `INDUSA` (plus numeric headers).
**Email:** self-serve email-and-SMS alert subscription (IndusAlerts).

Debit:

```
Rs.600.00 debited from your IndusInd Bank A/c XX1234 on 14-11-2026.
Avl Bal: Rs.9,400.00
```

Credit:

```
Rs.3,000.00 credited to your IndusInd Bank A/c XX1234 on 14-Nov-2026.
Avl Bal: Rs.12,400.00
```

**Quirks:** clean, predictable wording; the main risk is the header family and the
optional email. Fixture: 21.

### 4.13 Federal Bank

**SMS headers:** `FEDBNK`, `FEDADV`, `FEDOTP` (plus numeric headers).
**Email:** FedAlerts email via request; exact sender not verified.

Debit:

```
Rs.500.00 debited from A/c xx1234 on 17-Nov-2026 towards UPI/Merchant.
Avl Bal: Rs.9,500.00 -Federal Bank
```

Credit:

```
Rs.2,000.00 credited to A/c xx1234 on 17-Nov-2026 from NEFT. Avl Bal: Rs.11,500.00
-Federal Bank
```

**Quirks:** lowercase `xx` mask; the same headers carry Jupiter and (historically) Fi
account alerts, so the sender does not identify the brand. Fixture: 22.

### 4.14 RBL Bank

**SMS headers:** `RBLBNK`, `RBLCRD`, `RBLCCC`, `RBLBBB` (plus numeric headers).
**Email:** self-serve transaction alerts.

Debit (NACH autopay):

```
Rs.1,999.00 debited from your RBL Bank A/c XX1234 on 05-11-2026 towards NETFLIX INDIA
via NACH. UMRN RBLN202611050001234. Avl Bal Rs.23,456.78
```

Credit (representative):

```
Rs.2,000.00 credited to your RBL Bank A/c XX1234 on 05-11-2026 by NEFT.
Avl Bal Rs.25,456.78
```

**Quirks:** NACH/UMRN autopay wording; numeric headers are common. Fixture: 23.

### 4.15 AU Small Finance Bank

**SMS headers:** `AUBANK`, `AUBMSG`, `AUBSMS`, `AUDOST`, `AUITSM`.

Debit (short form):

```
Dr INR 250.00 from your AU Small Finance Bank A/c XX1234 on 11-11-2026 towards VPA
merchant@okaxis. Bal INR 7,500.00
```

Credit (short form):

```
Cr INR 1,000.00 to your AU Small Finance Bank A/c XX1234 on 11-11-2026.
Bal INR 8,500.00
```

**Quirks:** `Dr INR` / `Cr INR` abbreviations; plain `Bal`. Fixture: 24.

Email alert (verified 2026-12-29):

```
From: AU Small Finance Bank <cbsalerts@au.bank.in>
Subject: Transaction debit alert

Dear Customer, Your AU A/C X2996 has been debited by INR 113.00 on 29-DEC-2026
towards UPI/DR/672997956675/MR KISHAN SINGH/N. Available Balance: INR 2,269.43
```

The sender domain is `au.bank.in`. The date is `dd-MMM-yyyy`; the UPI segment
carries the 12-digit reference after `UPI/DR/`, followed by the merchant name.
Some merchant strings have extra bank/suffix segments (for example
`.../Bilinkit/HDFC/50200`), so the parser takes the first name after the
reference. Fixtures: 31–33.

### 4.16 HSBC India

**SMS headers:** `HSBCIN`, `HSBCBK`, `HSBCIM`, `HSBCEX`.
**Email:** `hsbc@mail.hsbc.co.in` (card transactions, verified).

Debit (credit card email):

```
We write to confirm that your Credit card no ending with 7777, has been used for
INR 2,258.36 for payment to DISTRICT MOVIES on 07 Jun 2026 at 23:21.
```

Debit (savings SMS, real wording):

```
HSBC: INR 1,234.56 is paid from your A/c 074-260***-006 to AMAZON on 20-Dec-25.
Your Avl Bal is INR 98,765.44 .
```

Credit (savings SMS):

```
HSBC: INR 50,000.00 is credited to your A/c 074-260***-006 as NEFT from CHAS A/c
***6983 of John Doe .
```

**Quirks:** account numbers with dots and stars; "is paid from"; the card email uses
"for payment to"; statement emails share the domain and must be ignored for spending.
Fixture: 25.

### 4.17 Standard Chartered India

**SMS headers:** `SCBANK`, `FROMSC`.

Debit (UPI, real wording):

```
Your a/c XX3421 is debited for Rs. 302.00 on 03-12-2025 15:49 and credited to a/c
XX1465 (UPI Ref no 487597904232)
```

Credit (NEFT, real wording):

```
Dear Customer, there is an NEFT credit of INR 48,796.00 in your account 123xxxx7655 on
1/11/2026.Available Balance:INR 97,885.05
```

**Quirks:** "debited ... and credited to" describes an internal UPI transfer, not two
separate transactions; `d/m/yyyy` dates; middle-masked account numbers. Fixture: 26.

### 4.18 DBS Bank India

**SMS header:** `DBSBNK`.
**Email:** DBS India notifications; exact sender not verified.

Debit:

```
Your DBS Bank Acct XX1234 debited with INR 1,500.00 on 19-Nov-2026.
Avl Bal INR 8,500.00
```

Credit:

```
Your DBS Bank Acct XX1234 credited with INR 5,000.00 on 19-Nov-2026.
Avl Bal INR 13,500.00
```

**Quirks:** "debited with" / "credited with" and `Acct`. Fixture: 27.

### 4.19 Jupiter

**Sender:** no bank header of its own. The savings account is hosted by Federal Bank
([Jupiter](https://jupiter.money/savings-account/)), so bank alerts arrive from `FEDBNK`;
Jupiter's app sends its own notifications/email from the jupiter.money domain.

Debit (representative):

```
Rs.250.00 debited from your Jupiter savings account XX1234 on 13-11-2026 to VPA
swiggy@ybl (SWIGGY). UPI Ref 615998877665. Avl Bal Rs.12,345.67
```

Credit (representative):

```
Rs.500.00 credited to your Jupiter savings account XX1234 on 13-11-2026 from VPA
rahul@okhdfcbank. UPI Ref 512345678901. Avl Bal Rs.12,845.67
```

**Quirks:** the brand in the body is not the bank in the sender; account mapping should
treat the Federal Bank account as the Jupiter account the owner recognises. Fixture: 28.

### 4.20 Fi Money

**Sender:** no bank header of its own; Federal Bank account. Fi's app-based banking was
discontinued in March 2026 and accounts are now accessed through Federal Bank's FedMobile
([TechCrunch](https://techcrunch.com/2026/03/11/india-neobank-fi-winds-down-banking-services-on-its-platform/)).

Historical credit (representative):

```
Rs.1,200.00 credited to your Fi account XX1234 on 10-03-2026 from VPA rahul@okhdfcbank
(RAHUL SHARMA). UPI Ref 512345678901. Avl Bal Rs.8,765.43
```

**Quirks:** treat Fi as legacy; do not build new Fi-specific features. The account is a
Federal Bank account now. Fixture: 29.

### 4.21 Paytm Payments Bank

**SMS header:** `PAYTMB`.

Historical debit (representative):

```
Rs.150.00 debited from your Paytm Payments Bank account XX1234 on 12-03-2026 to VPA
merchant@paytm. Ref 123456789012. Avl Bal Rs.2,345.67
```

**Quirks:** the RBI stopped new deposits/credits on 15 March 2024 and cancelled the bank's
licence on 24 April 2026 ([RBI](https://www.rbi.org.in/Scripts/BS_PressReleaseDisplay.aspx?prid=62621)).
Alerts are historical; the parser should not break on them, but no new ingestion path is
needed. Fixture: 30.

---

## 5. Parsing traps, in detail

This section is the heart of the problem. Each trap has an example, the wrong behaviour it
tempts, and what the parser should do instead. The numbered fixtures in brackets are the
regression test for that trap.

### 5.1 Money tokens and digit grouping

The amount may be written as `₹1,500.00`, `Rs.1,500`, `Rs 1500`, `INR 1,500.00`,
`Rs:100.00`, `Rs.1,23,456.78`, or with a trailing `/-`. Decimals are optional and paise may
be omitted. Indian digit grouping is **two digits** after the first group (`1,23,456.78`),
not the western three (`123,456.78) — and both appear in Indian banking text, because some
banks print western grouping on cards and statements.

What to do:

- accept ₹, INR and Rs/Rs. (including "Rs :" and "Rs:"), with or without a space;
- strip commas **and then validate** that the resulting number is plausible, rather than
  assuming a comma pattern;
- prefer the amount that is nearest the transaction verb, not the first money token in the
  message (the balance, the available limit or a fee can appear first);
- ignore money words that are part of a reference, date or account number;
- a value of zero or a negative value is not a transaction amount: reject.

Examples: `Rs.1,25,000.00 deposited` [02], `INR 13,30,614.75 has been credited` [17],
`Rs:100.00` [20], `INR 730` (no paise) [13].

### 5.2 Direction: a verb, a tense, and sometimes two verbs

Direction is never a sign. It is the verb, and Indian alerts use a wide vocabulary:

- debit side: `debited`, `debit`, `withdrawn`, `spent`, `paid`, `sent`, `purchase`,
  `charged`, `deducted`, `transferred`;
- credit side: `credited`, `deposited`, `received`, `refunded`, `reversed`, `cashback`.

Traps inside the direction itself:

- **Both verbs in one sentence.** A card UPI alert can say "Rs.6.00 is debited from your
  RuPay Credit Card and credited to VPA ..." — that is one debit, not a debit and a credit.
  Standard Chartered's "your a/c XX3421 is debited ... and credited to a/c XX1465" is one
  internal transfer. Direction must be taken from the verb attached to the **alerted
  account**, usually the first one.
- **Tense.** "Rs.199.00 **will be debited** ... on 25-Jun-2026" is an upcoming mandate, not
  a transaction. "Is debited" / "has been debited" / "was debited" are past. Do not count a
  future-tense alert.
- **Disclaimers and marketing.** Footers say "cashback will be credited", "amount will be
  debited within 24 hours", "your card may be blocked". A naive keyword count flips the
  direction. Match the transaction clause first; treat boilerplate separately.
- **Failure language.** "Transaction failed", "could not be debited", "declined" are not
  debits. "Amount reversed" is a credit.
- **Bill payments.** "We have received payment of INR 724 on your Credit Card" is a
  **credit to the card account** and a card-bill payment. It must not be added to spending.

Rule of thumb: find the transaction sentence, find the verb nearest the amount, and only
then decide. If both directions are equally plausible, refuse and park the alert.

Fixtures: 01/06 (same debit, different wording), 09 (card payment received), 16 (card
"spent"), 24 (Dr).

### 5.3 Masked accounts and finding the last four digits

| Form | Example | Expected last-4 |
| --- | --- | --- |
| Asterisks | `a/c **4321` | 4321 |
| X mask | `A/c XX1234`, `XXXX1234`, `XXXXXXXX4321` | last four visible digits |
| Words | `account ending 1234`, `ending in 1234`, `Credit Card ending 1234` | 1234 |
| Star prefix | `A/c *1234` | 1234 |
| Middle mask | `account 123xxxx7655` | 7655 |
| Card with split groups | `4001 XXXX XXXX 6002` | **6002**, not 4001 |
| HSBC style | `A/c 074-260***-006` | only three digits visible: treat last-4 as unknown |
| Bare number | `Card 5678`, `your a/c 1234` | 5678 / 1234 (assume the shown digits are the suffix) |
| No number | `Your A/C XXXXXXXXXXX is debited` | unknown |

Rules:

- prefer the **last** group of digits in a masked token; never take a middle group;
- if three or fewer digits are visible, the last-4 is unknown — do not pad or invent;
- if there is no account number, leave it empty and let the alert land **unmatched** for
  the owner to map; do not guess the account from the sender;
- watch out for other four-digit numbers nearby: years, times, references, OTPs, phone
  numbers. The account token is usually preceded by `a/c`, `ac`, `account`, `card`,
  `ending` or a mask.

Fixtures: 01/02/06 (different masks of 4321), 09 (middle mask decoy), 15 (no last-4).

### 5.4 Balance is not the amount, and a limit is not a balance

The single most common wrong import is parsing "Avl Bal" or "Available Credit Limit" as
the transaction amount. Both are usually larger than the amount and appear right next to
it.

Balance/limit markers seen in real alerts:

- balance: `Avl Bal`, `Avl. Bal`, `Available Balance`, `New Bal`, `Total Avail. Bal`,
  `Remaining Balance`, `Updated Balance`, `Bal`;
- credit limit: `Avl Lmt`, `Available Limit`, `Available Credit Limit`, `Credit Limit`;
- card amounts that are not the transaction: `Total Due`, `Minimum Amount Due`,
  `Outstanding`, `Amount Due`.

What to do:

1. Remove or mask the balance and limit spans **before** searching for an amount. Each
   alert should yield at most one balance-after and one available-limit value.
2. Require a transaction verb; a message with only a balance is not a transaction.
3. If two plain numbers remain and neither is labelled, pick the one nearest the
   transaction verb and flag low confidence.
4. Distinguish "available limit" (a card's headroom) from "balance" (cash in an account).
   A card alert has a limit; a savings alert has a balance.
5. Currency: if a foreign-currency amount and an INR amount both appear, the INR figure is
   what moved the account; keep the original currency/amount as metadata if useful.

Fixtures: 03 (available limit next to a card spend), 07 (available credit limit next to a
card transaction), 05 (balance-only — must be ignored), 15/16 (New Bal / Avl Lmt).

### 5.5 One alert can contain more than one transaction

Two very different cases:

- **Dual-account message.** ICICI sends `Acct XX1234 debited Rs 3,000.00 & Acct XX5678
  credited via IMPS. RRN 987654321098` — one SMS, two transactions. A correct importer
  either splits it into two entries (a debit and a credit) or parks it for review. It must
  not import the first amount and ignore the second, and must not net them to zero.
- **Digest/summary email.** Monthly statements and "here are your last 5 transactions"
  emails contain many amounts. They are not per-transaction alerts and should be skipped.

Also consider concatenated SMS: two separate alerts can arrive glued together by the
handset or gateway, producing two verbs and two amounts in one string.

Policy: count distinct direction+amount clauses. If there is exactly one, import. If there
are two and they are clearly a transfer between the owner's accounts, import both and let
transfer matching pair them. If the structure is ambiguous, store the alert with a review
status; never silently choose one.

Fixture: 08.

### 5.6 The counterparty is the messiest field

The payee can be:

- a UPI VPA: `swiggy@ybl`, `merchant@okaxis`;
- a merchant shown with the VPA: `VPA swiggy@ybl (SWIGGY)`;
- a card merchant: `at BLINKIT`, `towards PYU*BIGTREE ENTERTAINMENT`;
- a person: `from VPA rahul@okhdfcbank (RAHUL SHARMA)`;
- a bank transfer counterparty buried in a long RTGS sentence;
- a biller or card issuer: `ICICI BANK CREDIT CARD`;
- nothing at all, or an unhelpful channel label such as `UPI/Merchant`, `Mob Bk`,
  `NEFT`, `IMPS`.

What to do:

- prefer the human-readable name in parentheses when a VPA is also present;
- strip payment-gateway prefixes from card descriptors (`PYU*`, `RAZ*`, `PAYTM*`,
  `POS*`) but keep the remaining merchant string;
- do not treat `UPI`, `NEFT`, `IMPS`, `RTGS`, `Mob Bk`, `NACH` as payees;
- keep the raw narration when the cleaned payee is uncertain; a rules engine can match on
  the raw text later, and the account owner can recognise it;
- for a transfer between the owner's own accounts, the payee may be the owner's name or
  the other bank; transfer pairing, not payee text, is the reliable signal.

Fixtures: 01/06 (VPA + parenthetical), 03 (gateway prefix), 07 (Info: merchant),
13 (Merchant Name label), 14 (VPA), 17 (RTGS sender block), 26 (NEFT, no payee).

### 5.7 Dates: day-first, inconsistent, and sometimes absent

Formats seen across the fixtures and public examples:

- `12-11-26`, `12-11-2026`, `12/11/2026`, `12.11.2026` — day-month-year;
- `12-Nov-2026`, `12 Nov 2026`, `12-Nov-26`;
- `Nov 12, 2026`, `May 15, 2026`, `07 Jun 2026`;
- `1/11/2026` — single-digit day and month;
- `03-12-2025 15:49` — date with time in the body.

Rules:

- assume **dd/MM** (Indian convention) unless the value cannot be a day (for example a
  component greater than 12 forces the reading);
- two-digit years: treat 00–69 as 2000–2069 and 70–99 as 1970–1999 (adjust if the app's
  supported range differs);
- if the body has no date, use the received-at date and mark it as a fallback, rather than
  dropping the alert or inventing a date;
- ignore dates in disclaimers ("offer valid till"), statement periods and reference
  numbers; prefer the date next to the transaction amount/verb;
- sanitise implausible dates (far future, before the account existed) and fall back;
- store dates in the household's timezone (IST, UTC+05:30); a 23:50 IST transaction is
  still that calendar day in India.

Fixture 15 (`06/08/25`), 26 (`1/11/2026`), 03 (`11 Nov, 2026`), 13 (`29-05-2026`).

### 5.8 Reference numbers: useful, multiple, and sometimes absent

Common references:

- UPI: 12-digit reference, sometimes printed as `UPI Ref No 615223456789` or `UPI:1234`;
- IMPS: RRN (12 digits);
- NEFT/RTGS: UTR, often 16–22 alphanumeric characters (for example `UTIBR72026112700011461`);
- NACH/mandates: UMRN (for example `RBLN202611050001234`);
- cards: authorisation code (6 digits), sometimes a merchant reference;
- cheques: cheque number.

Traps: the IFSC (`UTIB0000004`) looks like a reference but is not; a sender account number
and a phone number are not references; an OTP or a customer ID can sit near the amount.
Prefer, in order: UPI reference/RRN, UTR, UMRN, authorisation code. Store the raw text too,
and use the reference as the first dedupe key (section 8.7).

Fixtures: 01/06 (same UPI ref in both channels), 08 (RRN), 17 (UTR plus IFSC noise),
23 (UMRN), 20 (ref no).

### 5.9 Card alerts are not bank-account alerts

A card transaction says `spent`, `used for a transaction of`, `purchase` or `charged`. A
bank-account debit says `debited`. The difference matters for accounting:

- a card purchase is spending **when it happens**;
- paying the card bill from the bank account is a **transfer**, not new spending — if it is
  counted as spending, every card rupee is counted twice;
- an "available limit" is not an outstanding balance;
- a refund or reversal credits the card and should reduce spending;
- an EMI conversion can create instalments; the original purchase and the instalments must
  not both be counted;
- international card transactions may show a foreign amount and an INR amount plus a
  markup fee.

Fixtures: 03/07/08/16 (card purchases and a card payment), 09 (bill payment received).

### 5.10 Autopay, mandates and future-dated debits

NACH/e-mandate/SI alerts come in pairs:

1. a **pre-debit notice**: "Rs.1,999.00 will be debited on 05-11-2026 for NETFLIX ... UMRN
   ...", or "your account will be debited";
2. an **execution alert**: "Rs.1,999.00 debited ... towards NETFLIX INDIA via NACH ...".

Only the execution is a transaction. Import the notice and you double-count (or date the
spend in the future). Also handle failure alerts ("could not be debited due to
insufficient funds") and mandate modifications/cancellations, which are not transactions.

Fixture: 23 is an executed NACH debit; the format note in 5.2 shows the future-tense
wording.

### 5.11 HTML email noise, forwarded mail and truncation

Bank email is a template, not a sentence. A realistic HTML body contains:

- tables whose **labels** carry the meaning (`Transaction Amount:`, `Merchant Name:`,
  `Date & Time:`) — the values may be in separate cells;
- images and tracking pixels whose URLs include account-ish query strings;
- inline CSS, media queries and hidden preheader text;
- HTML entities (`&nbsp;`, `&amp;`, `&#8377;` for ₹) and non-breaking spaces;
- anchor text and "view in browser"/"unsubscribe" footers;
- legal disclaimers that repeat words like "credit", "debit", "amount";
- forwarded/replied messages with a second set of headers and quoted older alerts;
- plain-text alternatives that are line-wrapped in the middle of a number.

What to do: convert to text first (strip script/style/head, turn `<br>` and block ends into
newlines, decode entities), collapse whitespace but keep line structure for clauses, remove
quoted history when a forwarded header is detected, and parse the **first** transaction
paragraph rather than the footer. Be careful not to join two numbers when removing a line
break (`Rs.1,500` + newline + `.00`).

Fixtures: 03 (HTML card email with a tracking pixel), 13 (HTML table), 11 (multi-line
email).

### 5.12 Duplicates, re-sends and lifecycle

The same economic transaction can arrive:

- by SMS and by email, with different masks and slightly different wording [01 + 06];
- again from the bank after a retry, or when the app re-reads a mailbox;
- as an authorisation hold and later as a settled transaction;
- as a UPI success and later a refund/reversal with a different reference;
- twice as a transfer: a debit in one account and a credit in another (both may be
  imported if the owner holds both accounts);
- later in a monthly statement import.

Dedupe design is in section 8.7. The fixture pair 01/06 exists to make the cross-channel
case concrete: the correct outcome is **one** imported transaction, keyed on the UPI
reference and a small date window, not two.

### 5.13 Bank identity is a hint, not a fact

One bank has many headers; two fintech brands share one partner bank; forwarded email
changes the sender to the owner's own address; a user may forward an SMS from an unknown
number. Detect the bank by combining, in order: authenticated sender domain/header,
explicit bank name in the body, statement format, account mapping. If the bank cannot be
determined, still store and parse the alert as "unknown bank" and let the owner map it —
do not drop it.

### 5.14 Language, encoding and truncation

- The ₹ sign and curly quotes are multi-byte UTF-8; strip or scrub invalid byte sequences
  and normalise non-breaking spaces.
- Some banks send Hindi or regional-language SMS (`खाते से ₹500.00 डेबिट`), and some mix
  transliteration. The same five fields are present; matching only English verbs will miss
  them. Start with English and keep the refusal behaviour for the rest.
- SMS can be truncated mid-sentence: the amount may be present but the balance, reference
  or date may be cut off. Parse what is there, mark missing fields, and never infer the
  missing part.
- Emoji and marketing characters appear in some subjects ("❗ You have done a UPI txn").

### 5.15 Alert types that are not transactions (and one that is)

Ignore: OTPs, login/security alerts, payment **requests** ("X has requested ₹500"),
collect requests, promotional offers, reward-point updates, limit changes, KYC reminders,
statement-ready notices, bill/EMI due reminders, "transaction declined/failed", mandate
pre-notices, and balance-only notifications [05].

Do not ignore: a cheque return/bounce or a bank fee that has actually been debited — the
verb is still a debit even though the alert is unpleasant. When in doubt, import the alert
as "needs review" rather than throwing it away.

---

## 6. The eight most important variations the parser must handle

These are the eight that break real parsers, in priority order. Each one has a fixture.

1. **Money notation and Indian digit grouping.** ₹, `Rs.`, `INR` and `Rs:` are the same
   rupee; commas are optional and may use lakh grouping (`1,25,000.00`) or western grouping
   (`125,000.00`); paise are optional. Strip commas and validate; never assume three-digit
   groups. Fixtures 02, 13, 17, 20.

2. **Direction is a verb, not a sign, and one alert can contain both verbs.** `debited by`,
   `debited for`, `sent to`, `spent on` and `credited to` all have to be understood, and
   "debited ... and credited to" is one transfer, not two transactions. Future-tense
   "will be debited" is not a transaction. Fixtures 01/06, 09, 16, 26.

3. **Masked account/card numbers in many shapes.** `XX1234`, `**1234`, `XXXX1234`,
   `ending 1234`, `ending in 1234`, `A/c *1234`, `123xxxx7655`, and card numbers where the
   real last-4 is the **final** group (`4001 XXXX XXXX 6002`). Some alerts show no account
   at all; leave last-4 empty and route to review instead of guessing. Fixtures 01, 09, 15.

4. **The amount is not the balance and not the credit limit.** `Avl Bal`, `New Bal`,
   `Total Avail. Bal`, `Available Balance`, `Avl Lmt` and `Available Credit Limit` sit
   next to the transaction amount and are usually bigger. Remove label-led balance/limit
   spans before scanning for the amount, and require a transaction verb. Fixture 05 must
   produce no transaction; 03/07/16 must not pick the limit.

5. **One alert can carry more than one transaction.** A dual-account ICICI SMS, a
   concatenated pair of SMSes, or a digest email. Count distinct clauses; split transfers
   or park for review; never import only the first amount, and never net a debit against a
   credit. Fixture 08.

6. **The counterparty is unstructured.** VPA, merchant, person, bank or nothing; gateway
   prefixes (`PYU*`, `RAZ*`); parenthetical names; "Info: UPI-..." labels; RTGS sender
   blocks. Prefer the human name when present, strip gateways, never use a channel word as
   the payee, and keep the raw narration for rules. Fixtures 01, 03, 07, 13, 17, 26.

7. **Dates are day-first, inconsistent, and sometimes missing.** `12-11-26`, `12/11/2026`,
   `12-Nov-2026`, `Nov 12, 2026`, `1/11/2026`. Assume dd/MM, handle two-digit years, and
   fall back to the received date (flagged) when the body has none. Fixtures 03, 13, 15, 26.

8. **Duplicates and lifecycle are normal, not exceptional.** The same purchase arrives by
   SMS and email; an authorisation is followed by a settlement; a transfer appears as a
   debit in one account and a credit in another; a mailbox is re-read. Key on the best
   reference (UPI ref/RRN/UTR/UMRN), then on a content fingerprint within a tight date
   window, and show uncertain cases for review. Fixtures 01 + 06.

Two more worth a regression test even though they are not in the top eight: **HTML/table
email bodies** (fixture 13) and **autopay pre-notices vs executed debits** (fixture 23 and
the wording in 5.10).

---

## 7. The fixture set

Location: [test/fixtures/files/bank_alerts](../../test/fixtures/files/bank_alerts/). It
contains 30 plain-text alerts and a README with the expected parse for each one.

Why plain text: the parser and its tests do not need a mail server, a phone or an IMAP
account. A test reads the file, takes the body after the blank line, optionally passes the
sender line, and asserts the parsed fields. The README's table is the source of truth for
amount, direction, date, last-4, payee, reference and balance.

Coverage:

- all 21 banks in the task, at least one alert each;
- channel variety: SMS with DLT prefixes, plain-text email, HTML email with a tracking
  pixel, HTML table email, multi-line email;
- direction and channel variety: UPI debit and credit, salary/NEFT/IMPS/RTGS credits,
  card purchases, NACH autopay;
- trap fixtures: balance-only (05), cross-channel duplicate (01 + 06), two transactions in
  one SMS (08), no last-4 (15), credit limit next to amount (03/07/16), card bill payment
  (04/09).

Gaps deliberately left for later: Hindi/regional SMS, forwarded email with quoted history,
base64/multipart-only emails, ATM cash withdrawals, cheque returns, international card
transactions, statement emails, and real (scrubbed) inbox samples from the owner. When the
owner's real alerts arrive, scrub account numbers and names and add them — real templates
beat reconstructions.

Suggested test contract (Minitest, illustrative):

```
raw   = file_fixture("bank_alerts/01_hdfc_sms_upi_debit.txt").read
body  = raw.split("\n\n", 2).last
alert = BankAlert::Parser.parse(body, sender: "VM-HDFCBK-S")

assert_equal "debit", alert.direction.to_s
assert_equal BigDecimal("1500.00"), alert.amount
assert_equal Date.new(2026, 11, 12), alert.occurred_on
assert_equal "4321", alert.account_last4
```

---

## 8. Practical ingestion into a self-hosted Rails app

The target shape:

    Bank  ->  registered email address  ->  dedicated Gmail mailbox (or own domain)
                                                  |
                                       Gmail filter/label (optional)
                                                  |
                         Rails job  ->  IMAP poll (or Gmail API)
                                                  |
                    raw alert saved  ->  parse  ->  dedupe  ->  match account  ->  import / review

SMS is a second input for transactions that never reach email. The rest of this section is
about making the email path reliable without over-engineering it.

### 8.1 Before writing any code: make the alerts arrive

1. Register the household's email address with every bank, card and account. Alerts are
   per account, so a second savings account or a new card needs its own registration.
2. In each bank's alert settings, enable debit **and** credit alerts, and set the minimum
   amount to the lowest value offered (many default to ₹5,000 or send only security
   alerts).
3. Use one dedicated mailbox for alerts. Do not mix it with the owner's personal mail:
   app-password/IMAP access to a mailbox is broad, and a dedicated mailbox limits the
   damage and the noise.
4. Send a small test transaction and confirm the alert arrives with the sender and format
   visible. Save that first real alert (scrubbed) as a fixture.

### 8.2 Gmail app password + IMAP (simplest for a self-hosted app)

Gmail still supports IMAP with an app password for personal accounts. The steps:

1. Turn on 2-Step Verification on the Google account. App passwords only exist for
   accounts with 2FA enabled ([Google Account Help](https://support.google.com/accounts/answer/185833)).
2. Create an app password at the Google Account app-passwords page; Google shows a
   16-character password once. Use it for the app, not the normal account password.
3. Configure the mailbox: host `imap.gmail.com`, port `993`, SSL/TLS on, username = the
   full Gmail address, password = the app password, folder = `INBOX` (or a label folder
   such as `BankAlerts` once a filter exists).
4. For a personal Gmail account, IMAP access is always on (Google removed the toggle in
   January 2025); the client just has to sign in ([Gmail Help](https://support.google.com/mail/answer/7126229)).
5. Know the limits: app passwords are revoked when the account password changes; they are
   not available for accounts with Advanced Protection or, usually, work/school accounts;
   Gmail allows up to 15 simultaneous IMAP clients per account
   ([Gmail Help](https://support.google.com/mail/answer/7126229)).

Trade-off: an app password grants **full mailbox access** to whatever account it is
created on. That is why it should be a dedicated mailbox, not the owner's primary Gmail.
The more secure alternative is OAuth with a read-only Gmail scope (section 8.5).

### 8.3 Gmail filters and labels

A filter keeps alerts out of spam/promotions and gives the importer a clean folder to poll.
In Gmail: *Settings -> Filters and Blocked Addresses -> Create a new filter*, or use the
search box's *Show search options* ([Gmail Help](https://support.google.com/mail/answer/6579)).

Example filter criteria (one filter per bank, or one combined):

    from:(hdfcbank.net OR hdfcbank.bank.in)
    from:(icici.bank.in OR icicibank.com)
    from:(axis.bank.in)
    from:(sbi.co.in)
    from:(mail.hsbc.co.in)
    subject:(transaction alert OR debit alert OR credit alert)

Actions: apply label "BankAlerts", *Never send it to Spam*, mark as important, and
optionally forward to the dedicated mailbox. Two caveats:

- a filter only affects **new** mail, so messages already in spam must be found and marked
  "not spam" once;
- a filter that forwards only matching messages is set up from the filter screen, not from
  the account-wide forwarding toggle ([Gmail Help](https://support.google.com/mail/answer/10957)).

### 8.4 Forwarding to a dedicated mailbox

If the owner wants to keep bank mail in their main Gmail and have the app read a separate
mailbox:

1. In Gmail, *Settings -> Forwarding and POP/IMAP -> Add a forwarding address*; Google
   sends a verification link to the destination, and forwarding only starts after it is
   clicked.
2. For selective forwarding, turn off account-wide forwarding and add "Forward it to" as a
   filter action instead.
3. Google forwards all new messages **except spam**, and only messages received after the
   forwarding is set up ([Gmail Help](https://support.google.com/mail/answer/10957)). Keep
   Gmail's copy in the inbox so the owner still sees alerts.
4. The destination can be another Gmail account, a mailbox at the owner's domain
   (Fastmail, Migadu, Zoho and similar all offer IMAP), or a local mail server. A local
   Postfix + ActionMailbox setup is possible but is a lot of infrastructure for one
   household; IMAP polling of a hosted mailbox is simpler and has fewer moving parts.

### 8.5 The alternative: Gmail API with read-only OAuth

Instead of an app password, register a Google Cloud project, enable the Gmail API, request
the read-only scope and store a refresh token. This is what the open-source
[monthly-expense-tracker](https://github.com/AryanRawat2001/monthly-expense-tracker) does.
Advantages: no broad mailbox password, revocable per app, and batch fetching of up to 100
messages per request. Costs: a Google Cloud project, consent screen, token refresh and the
7-day refresh-token expiry that Google applies to apps still in "Testing" mode. For a
single household, app password + dedicated mailbox is less work; OAuth is the better
long-term choice if the app is shared with other households.

### 8.6 Implementing the IMAP poll in Rails

The Rails bundle already contains what is needed: `net-imap` and the `mail` gem are
dependencies of Action Mailbox/Mailer, so no new dependency is required for a basic poll.

A robust poll loop:

1. connect with TLS, log in, select `INBOX` (or the label/folder);
2. search by UID for `UNSEEN` or `SINCE <date>`; fetch `BODY.PEEK[]` so the message is not
   marked read until it is safely stored;
3. parse with `Mail`, record `Message-ID` (or a SHA-256 of the raw message when the header
   is missing) as the external id;
4. extract the best body: prefer `text/plain`, fall back to `text/html` converted to text
   with Nokogiri; strip script/style/head, decode entities, keep paragraph breaks;
5. persist the raw alert plus the parsed fields in one transaction, then mark the message
   `Seen`;
6. dedupe on the external id so a crash between "fetch" and "mark seen" cannot create a
   duplicate;
7. run the job every minute or two. IMAP IDLE is possible but adds reconnect complexity;
   polling Gmail every 1-2 minutes is well within its limits;
8. record sync health (last successful poll, messages seen, parse failures) and surface it
   in the app, because a silently broken app password is the most likely failure mode.

Gmail notes: the 15-client limit is per account, so one polling job plus the owner's phone
and desktop is fine; long-running idle connections can hit "too many simultaneous
connections" if the job leaks connections, so always log out in an `ensure` block. App
passwords are revoked on password change — the app should show a clear "mailbox
authentication failed" state rather than silently importing nothing.

### 8.7 Dedupe in practice

Use layers, cheapest first:

1. **Mailbox identity.** Email `Message-ID` is unique per message; the mailbox UID is not
   stable across folders/accounts. Store the Message-ID (or a hash of the raw email).
2. **Bank reference.** UPI reference/RRN/UTR/UMRN is the best natural key. Normalise case
   and punctuation, and treat the same reference as the same transaction.
3. **Content fingerprint.** When there is no usable reference, hash
   (`direction`, `amount`, `occurred_on`, `last4`, normalised payee) and compare within a
   window (same day, or plus/minus one day for late email). This is what catches the
   SMS+email pair [01 + 06].
4. **Cross-channel collision handling.** If an SMS and an email produce the same
   fingerprint, keep the one with more detail (usually email) and link the other as the
   duplicate, rather than creating two entries.
5. **Own-account transfers.** A debit in account A and a credit in account B for the same
   amount on the same or near date is likely a transfer; pair them so the household's
   reports do not count a movement as spending.
6. **Pending vs settled.** An authorisation hold and the later posted transaction share
   amount/merchant but may have different references. Prefer the posted one; do not count
   both.
7. **Uncertain cases.** If two alerts are similar but cannot be proven duplicates, keep
   both and flag "possible duplicate" for the owner. Silently dropping a real transaction
   is worse for a financial record than showing a duplicate that can be deleted.

False-positive caution: two genuinely separate ₹20 payments to the same tea shop on the
same day should both survive. A content fingerprint alone would merge them, so use the
reference first, and a time window only as a fallback with review.

### 8.8 Delivery delays and missing alerts

No alert does not mean no transaction. Reasons an alert can be missing or late:

- the bank only sends above a threshold (ICICI's documented debit alert covers debits over
  ₹5,000);
- small UPI payments are no longer SMS'd at HDFC, and from 1 January 2027 the SMS floor
  moves to ₹500 across banks (email remains for all amounts);
- email alerts are opt-in and may not be enabled for a particular account or card;
- alerts are delayed minutes to hours, or land in spam/promotions;
- SBI's dependable email is the statement, not a per-transaction alert;
- the mailbox credential expired, so the app is reading nothing.

Design responses: show a "last successful sync" status; show a warning when sync has been
silent for an unusual period; let the owner import statements as a backstop and reconcile;
never compute "spend = 0" from "no alerts". From 2027 the email channel should become
near-complete, but "complete" still depends on the bank having the right address and the
owner leaving alerts switched on.

### 8.9 Security and privacy

- Use a dedicated mailbox with 2FA, and an app password that can be revoked.
- Verify the sender domain and SPF/DKIM/DMARC; never parse an email just because the
  display name says "HDFC".
- Do not click links, load remote images, open attachments or render the alert HTML in the
  app.
- Treat the body as data. If an LLM is used for parsing or classification, isolate it,
  disable tools, and verify every extracted value against the raw text.
- Keep raw alerts only as long as needed for audit/retry, and keep PII (account suffixes,
  balances, merchant names) out of logs. Use a family-scoped record so tenancy rules are
  preserved.
- Give the owner a way to see, correct and delete imported alerts and their transactions.

### 8.10 Operations checklist (single household)

- [ ] Dedicated mailbox created; 2FA on; app password stored in the app's encrypted
      settings, never in git.
- [ ] One Gmail filter per bank domain; label "BankAlerts"; never-spam enabled.
- [ ] Test transaction: alert arrives in the mailbox and is parsed.
- [ ] Account mapping filled for every account/card last-4; unmatched alerts visible.
- [ ] Sync job scheduled every 1-2 minutes; last-sync health shown.
- [ ] Parse failures listed with the raw text, and a retry action.
- [ ] Alert when the mailbox has not been readable for a day (credential expired, etc.).
- [ ] Monthly statement import available as a reconciliation backstop.
- [ ] App password rotated when the Google password changes.

---

## 9. What I recommend for this app

**Build the email path first.** It is the channel the RBI is making complete from 1 January
2027, it carries the most detail, and it does not depend on a phone staying online. The
simplest version for one household is a dedicated Gmail mailbox, an app password and a
1-2 minute IMAP poll; the more secure version is a read-only Gmail OAuth app. Either way
the parser and fixture set are the same.

**Keep SMS as a second source, not the foundation.** A phone relay is useful for the larger
transactions that SMS still carries, and for banks that are slow to email, but it will
never be complete: thresholds, per-account settings and the 2027 SMS floor guarantee gaps.

**Make wrong imports the exception.** The parser should refuse when direction or amount is
missing and should park ambiguous cases (two transactions, no account, conflicting verbs)
for the owner. A small "needs review" list builds trust; a wrong number quietly added to
the ledger destroys it.

**Dedupe before importing.** Message-ID, then UPI/RRN/UTR/UMRN, then a content fingerprint
with a tight window. The SMS+email duplicate is the common case, not an edge case.

**Do not let card mechanics double-count.** A card purchase and the card-bill payment that
settles it are one spend, not two. Treat bill payments as transfers and pair own-account
movements.

**Plan for statements.** Even in 2027, a missing alert or a disabled setting is possible; a
monthly statement import gives the owner a way to reconcile and keeps the app honest when
the alert stream has a hole.

**Options, with the trade-off stated plainly**

| Option | Effort | Security | Completeness | Verdict |
| --- | --- | --- | --- | --- |
| Gmail app password + IMAP on a dedicated mailbox | Low | Medium: broad mailbox access, revocable | Email alerts only; SMS separate | Best first version for one household |
| Gmail API with read-only OAuth | Medium (Cloud project, consent, token refresh) | High: scoped, revocable per app | Same as above | Better if the app is shared or the owner wants minimal credentials |
| Forwarding to an own-domain mailbox + IMAP | Medium | Medium-high: separate provider, own credentials | Same as above | Good if the owner does not want to use Gmail |
| Local Postfix/ActionMailbox | High | High control | Same as above | Overkill for one household |
| Phone SMS relay | Low app, ongoing device maintenance | Medium | Incomplete by design | Keep as a secondary source |

**Suggested next steps for the importer:** (1) wire the parser to the fixture README and
make the 30 expectations a test; (2) add sender-domain allow-listing with SPF/DKIM checks;
(3) implement the dedupe layers; (4) add a review queue for unmatched/ambiguous alerts;
(5) add statement import as a reconciliation path; (6) re-check the email-alert settings
with the owner bank by bank before promising completeness.

---

## 10. Sources and verification log

All links accessed 28 November 2026 unless stated.

**Regulation and alert rules**

- RBI, *Customer Protection - Limiting Liability of Customers in Unauthorised Electronic
  Banking Transactions* (6 July 2017, DBR.No.Leg.BC.78/09.07.005/2017-18):
  https://www.rbi.org.in/scripts/FS_Notification.aspx?Id=11040 — SMS alerts mandatory, email
  alerts where registered.
- RBI, *(Commercial Banks - Responsible Business Conduct) Third Amendment Directions, 2026*
  (24 June 2026, RBI/2026-27/167): https://www.rbi.org.in/Scripts/NotificationUser.aspx?Id=13543
  — paras 76C-76H: SMS above ₹500, email for all electronic transactions where an address
  is provided, delivery timestamp, from 1 January 2027.
- RBI, matching directions for payments banks (RBI/2026-27/169):
  https://www.rbi.org.in/Scripts/NotificationUser.aspx?Id=13545 — same alert clauses.
- RBI, Paytm Payments Bank business restrictions FAQ (no deposits/credits after 15 March
  2024): https://www.rbi.org.in/commonman/english/Scripts/FAQs.aspx?Id=3573
- RBI, *Cancellation of licence - Paytm Payments Bank Limited* (24 April 2026):
  https://www.rbi.org.in/Scripts/BS_PressReleaseDisplay.aspx?prid=62621
- Economic Times, *HDFC Bank UPI SMS alert changes from January 1, 2027* (28 November 2026):
  https://economictimes.indiatimes.com/wealth/save/hdfc-bank-upi-sms-alert-changes-from-january-1-2027-bank-wont-send-alerts-for-these-upi-transactions/articleshow/136239659.cms
  — no SMS for UPI of ₹500 or less; email continues for all UPI.

**SMS headers and sender identity**

- TRAI, *Compiled list of SMS Headers for sending commercial communication*:
  https://trai.gov.in/node/7411 — compiled header list, explanations and downloads.
- Sender-ID anatomy explainer (prefix/header/suffix, DLT category letters):
  https://laguresearchlabs.com/blog/indian-sms-sender-ids-trai-headers
- Axis Bank, *How to identify genuine Axis Bank communication*:
  https://application.axis.bank.in/webforms/axis-support/Blogs/identify_genuine.aspx —
  transaction header AXSBKT, service AXSBKS, promo AXISMRP; transaction email
  alerts@axis.bank.in, statements cc.statements@axis.bank.in, promo domain.
- SBI phishing guide (official domains, @sbi.co.in and header examples):
  https://www.phishguard.co.in/guides/sbi-phishing

**Bank alert behaviour and setup**

- HDFC Bank, InstaAlerts product page (charges, mandatory alerts free):
  https://www.hdfc.bank.in/ways-to-bank/digital-banking/phone-banking/instaalerts
- HDFC Bank, older InstaAlert eligibility page (threshold-based subscription alerts):
  https://v.hdfc.bank.in/htdocs/mobile/instaAlert.html
- Numero, *Bank transaction email alerts - Indian banks* (reviewed 20 October 2026):
  https://hellonumero.com/bank-email-alerts/india — per-bank email-alert availability,
  thresholds, registration routes.
- Numero, HDFC guide: https://hellonumero.com/bank-email-alerts/hdfc-bank — small-UPI SMS
  cutback, per-account InstaAlerts.
- Numero, ICICI guide: https://hellonumero.com/bank-email-alerts/icici-bank — ₹5,000 debit
  threshold, 15 paise/SMS, 3-working-day registration, NRI email caveat.
- Jupiter, savings account (Federal Bank partner):
  https://jupiter.money/savings-account/
- TechCrunch, *India neobank Fi winds down banking services* (11 March 2026):
  https://techcrunch.com/2026/03/11/india-neobank-fi-winds-down-banking-services-on-its-platform/

**Real alert formats and open-source parsers**

- *monthly-expense-tracker* — read-only Gmail ingestion with per-bank email parsers tuned
  to a real Indian inbox; documents HDFC, ICICI, Axis and HSBC sender addresses and
  wordings: https://github.com/AryanRawat2001/monthly-expense-tracker
- *expense_tracker* (narendran-kannan) — HDFC/IDFC FIRST senders and HTML-email handling:
  https://github.com/narendran-kannan/expense_tracker
- *BankSMSParser* — 120+ bank SMS parsers and test fixtures with realistic Indian SMS
  wordings (used for the SMS templates and edge cases):
  https://github.com/rahatsayyed/BankSMSParser
- Economic Times, *A new weapon against online payment frauds* (8 July 2024) — real ICICI
  and HDFC alert examples, including a quoted ICICI UPI SMS:
  https://economictimes.indiatimes.com/wealth/save/a-new-weapon-against-online-payment-frauds-timely-alerts-on-transactions-via-upi-debit-card-credit-card-net-and-mobile-banking/articleshow/110484847.cms

**Gmail / IMAP mechanics**

- Google Account Help, *Sign in with app passwords*:
  https://support.google.com/accounts/answer/185833
- Gmail Help, *Add Gmail to another email client* (IMAP, app password, 15-client limit):
  https://support.google.com/mail/answer/7126229
- Gmail Help, *Create rules to filter your emails*:
  https://support.google.com/mail/answer/6579
- Gmail Help, *Automatically forward Gmail messages to another account*:
  https://support.google.com/mail/answer/10957

**Verification notes**

- TRAI's published header file is dated 16 June 2020 (page refreshed 2024). Headers are
  added continuously; the list is a starting point, not a complete 2026 registry. Spot
  checks against a live header-lookup service agreed for HDFCBK, ICICIB, SBIBNK, AXISBK,
  KOTAKB, YESBNK, CANBNK, UNIONB, INDUSB, HSBCIN, SCBANK and PAYTMB.
- Email sender addresses marked Verified come from open-source projects that document
  tuning against a real inbox, or from the bank's own page (Axis). All other email
  addresses are the bank's domain plus a conventional local part and must be confirmed
  from the owner's mailbox before being used in a filter.
- The fixtures are synthetic. Their amounts, accounts, people and references are invented;
  the wordings are reconstructions, not copies of any customer's messages.
