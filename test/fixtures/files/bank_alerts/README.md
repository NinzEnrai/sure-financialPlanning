# Indian bank transaction alert fixtures

Synthetic plain-text copies of Indian bank transaction alerts, for developing and
testing the bank-alert importer (SMS and email). Every account number, card number,
person, merchant, reference and balance here is **fake**. The wordings are
reconstructions from publicly documented formats, not copies of any real customer's
messages. See [docs/financial-planning/indian-bank-alerts.md](../../../docs/financial-planning/indian-bank-alerts.md)
for the full format research, sender IDs and parsing traps.

This directory contains no executable test code; it is a fixture set plus this map.

## File format

Each file is one alert "as received". The first lines are a synthetic delivery
envelope (blank line after it), then the message body exactly as the alert channel
would present it:

    From: VM-HDFCBK-S
    To: 98XXXXXX21
    Received: 2026-11-12 19:42 IST

    Rs.1,500.00 debited from a/c **4321 on 12-11-26 ...

Conventions:

- **SMS fixtures** use the DLT sender header a phone would show (for example
  `VM-HDFCBK-S`). The `VM-` prefix is added by the operator and varies; the six
  characters in the middle are the registered header.
- **Email fixtures** use `From`, `To`, `Subject` and `Date` headers, then a body
  that may be plain text or HTML. HTML emails are included on purpose.
- The body is what the importer parses. The envelope is for attribution and for
  matching the sender to a bank; a real importer gets these from IMAP/SMS metadata,
  not from the body.
- Amounts are absolute (always positive); direction is recorded separately, mirroring
  the importer's `direction` field.

## How to use them

In a Minitest fixture test (illustrative, not committed here):

    raw   = file_fixture("bank_alerts/01_hdfc_sms_upi_debit.txt").read
    body  = raw.split("\n\n", 2).last
    alert = BankAlert::Parser.parse(body, sender: "VM-HDFCBK-S")

The expected values below are what a correct parser should produce. `bank_key` is
best-effort for fintech fixtures (Jupiter and Fi ride on partner-bank senders).
Fields follow the parser contract: `direction`, `amount`, `occurred_on`,
`account_last4`, `payee`, `reference`, `balance_after`, `currency`.

## Fixture map

| File | Bank | Channel | Direction | Amount (₹) | Date | Last4 | Payee | Reference | Balance after | What it tests |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 01_hdfc_sms_upi_debit.txt | HDFC Bank | SMS (VM-HDFCBK-S) | debit | 1,500.00 | 2026-11-12 | 4321 | SWIGGY (VPA swiggy@ybl) | 615223456789 | 24,500.75 | Baseline SMS: Rs., Indian date, ** mask, VPA, Avl Bal |
| 02_hdfc_sms_salary_credit_lakh.txt | HDFC Bank | SMS (VM-HDFCBK-S) | credit | 1,25,000.00 | 2026-11-01 | 4321 | ACME TECHNOLOGIES PVT LTD | — | 1,49,500.75 | Income direction; lakh comma grouping; deposited to |
| 03_hdfc_email_card_spend_html.txt | HDFC Bank | Email (alerts@hdfcbank.net) | debit | 2,499.00 | 2026-11-11 | 1234 | BIGTREE ENTERTAINMENT (PYU* gateway) | — | — (available limit 1,00,000.00) | HTML email, card wording 'is debited ... towards', tracking pixel, limit is not amount |
| 04_hdfc_email_card_bill_payment.txt | HDFC Bank | Email (alerts@hdfcbank.net) | debit | 6,540.00 | 2026-11-10 | 9999 | ICICI BANK CREDIT CARD | — | — | Card-bill payment from savings; no date in body (fall back to received date); must not double-count spend |
| 05_hdfc_sms_balance_only.txt | HDFC Bank | SMS (VM-HDFCBK-S) | none — not a transaction | — | 2026-11-28 | 4321 | — | — | 45,210.50 | Balance-only notification; must be ignored, never imported |
| 06_hdfc_email_duplicate_of_01.txt | HDFC Bank | Email (alerts@hdfcbank.net) | debit | 1,500.00 | 2026-11-12 | 4321 | SWIGGY (VPA swiggy@ybl) | 615223456789 | 24,500.75 | Same transaction as fixture 01 by email: must import once, not twice |
| 07_icici_email_card_limit_trap.txt | ICICI Bank | Email (credit_cards@icici.bank.in) | debit | 634.00 | 2026-05-15 | 5678 | AMAZON PAY IN E COMMERCE | — | — (available credit limit 2,58,712.00) | Month-name date; 'used for a transaction of INR'; credit limit must not be taken as amount |
| 08_icici_sms_multi_transaction.txt | ICICI Bank | SMS (VM-ICICIB-S) | debit + credit (two transactions) | 3,000.00 each | 2026-11-18 | 1234 (debit) / 5678 (credit) | IMPS transfer between own accounts | RRN 987654321098 | — | One alert, two transactions; must split or skip for review, never import as one |
| 09_icici_email_card_payment_received.txt | ICICI Bank | Email (credit_cards@icici.bank.in) | credit | 724.00 | 2026-07-15 | 6002 (final group of 4001 XXXX XXXX 6002) | ICICI credit card bill payment | — | — | Card bill payment received; masked card number has decoy first group; excluded from spend |
| 10_sbi_sms_upi_debit.txt | State Bank of India | SMS (JD-SBIBNK-S) | debit | 500.00 | 2026-11-20 | 1234 | merchant@upi | 123456789012 | 9,500.00 | SBI 'is debited by'; XXXX mask; '-SBI' footer; dd/MM/yy |
| 11_sbi_email_neft_credit_multiline.txt | State Bank of India | Email (onlinesbi@sbi.co.in) | credit | 2,50,000.00 | 2026-11-16 | 4321 | ACME TECHNOLOGIES PVT LTD | 123456789012 | 3,72,500.75 | Multi-line email, NEFT credit, lakh commas, signature footer |
| 12_axis_sms_inr_debit.txt | Axis Bank | SMS (AX-AXSBKT-S) | debit | 1,500.00 | 2026-11-06 | 1234 | Amazon | — | 8,500.00 | INR prefix; 'Info: UPI-<merchant>'; dd-MM-yyyy |
| 13_axis_email_card_table_html.txt | Axis Bank | Email (alerts@axis.bank.in) | debit | 730.00 | 2026-05-29 | 4321 | BLINKIT | — | — | HTML table with labels; HTML entity; amount has no decimals |
| 14_kotak_sms_upi_sent.txt | Kotak Mahindra Bank | SMS (VM-KOTAKB-S) | debit | 800.00 | 2026-11-09 | 1234 | swiggy@upi | — | 9,200.00 | 'Sent Rs ... from ... to <VPA>' wording |
| 15_idfc_sms_inr_debit_no_last4.txt | IDFC FIRST Bank | SMS (VM-IDFCFB-S) | debit | 68.00 | 2025-08-06 | — (account fully masked) | — | — | 9,500.00 | No last-4; dd/MM/yy ambiguity; 'New Bal'; no merchant |
| 16_yes_sms_card_spend_limit.txt | YES Bank | SMS (VM-YESBNK-S) | debit | 2,000.00 | 2026-11-21 | 5678 | SWIGGY (@UPI_SWIGGY) | — | — (Avl Lmt 78,500.00) | Credit-card 'spent on ... Card NNNN @UPI_MERCHANT'; Avl Lmt is not transaction amount |
| 17_canara_sms_rtgs_credit_lakh.txt | Canara Bank | SMS (VM-CANBNK-S) | credit | 13,30,614.75 | 2026-11-27 | 6785 | AXIS MUTUAL FUND REDEMPTION PO | UTR UTIBR72026112700011461 | 26,79,815.88 | Very long alert; lakh commas; many numbers (IFSC, sender A/c, UTR); 'Total Avail. Bal' |
| 18_pnb_sms_debit.txt | Punjab National Bank | SMS (VM-PNBSMS-S) | debit | 7,519.00 | 2026-11-03 | 0340 | — | — | 42,481.00 | 'debited for' with no merchant; dd-MMM-yyyy; integer amount without decimals |
| 19_bob_sms_credit_inr.txt | Bank of Baroda | SMS (VM-BOBSMS-S) | credit | 5,000.00 | 2026-11-05 | 1234 | — (NEFT credit) | — | 9,700.00 | 'credited with INR ... by NEFT'; no counterparty |
| 20_union_sms_mobile_banking_debit.txt | Union Bank of India | SMS (VM-UNIONB-S) | debit | 100.00 | 2026-11-08 | 1234 | Mob Bk (mobile banking) | 123456789000 | 9,900.00 | Rs: with colon; A/c *1234; timestamp in body; 'by Mob Bk ref no' |
| 21_indusind_sms_credit.txt | IndusInd Bank | SMS (VM-INDUSB-S) | credit | 3,000.00 | 2026-11-14 | 1234 | — | — | 12,400.00 | Plain 'credited to your ... A/c' with dd-MMM-yyyy |
| 22_federal_sms_debit.txt | Federal Bank | SMS (VM-FEDBNK-S) | debit | 500.00 | 2026-11-17 | 1234 | UPI/Merchant | — | 9,500.00 | Lowercase 'xx' mask; 'towards UPI/Merchant'; '-Federal Bank' footer |
| 23_rbl_sms_nach_autodebit.txt | RBL Bank | SMS (VM-RBLBNK-S) | debit | 1,999.00 | 2026-11-05 | 1234 | NETFLIX INDIA | UMRN RBLN202611050001234 | 23,456.78 | NACH autopay; UMRN; 'via NACH' |
| 24_au_sms_dr_inr_debit.txt | AU Small Finance Bank | SMS (VM-AUBANK-S) | debit | 250.00 | 2026-11-11 | 1234 | merchant@okaxis | — | 7,500.00 | Short 'Dr INR' form; plain 'Bal' not 'Avl Bal' |
| 25_hsbc_email_card.txt | HSBC India | Email (hsbc@mail.hsbc.co.in) | debit | 2,258.36 | 2026-06-07 | 7777 | DISTRICT MOVIES | — | — | HSBC card email wording; 'payment to <merchant>'; dd Mon yyyy |
| 26_scb_sms_neft_credit.txt | Standard Chartered India | SMS (VM-SCBANK-S) | credit | 48,796.00 | 2026-11-01 | 7655 | — (NEFT credit) | — | 97,885.05 | d/m/yyyy date; account middle-mask 123xxxx7655; 'Available Balance:INR' |
| 27_dbs_sms_upi_debit.txt | DBS Bank India | SMS (VM-DBSBNK-S) | debit | 1,500.00 | 2026-11-19 | 1234 | — | — | 8,500.00 | 'Acct ... debited with INR'; no merchant; dd-MMM-yyyy |
| 28_jupiter_sms_upi_debit.txt | Jupiter (Federal Bank account) | SMS (VM-FEDBNK-S, partner bank) | debit | 250.00 | 2026-11-13 | 1234 | SWIGGY (VPA swiggy@ybl) | 615998877665 | 12,345.67 | Fintech brand on partner bank sender ID; bank may be inferred as Federal |
| 29_fi_email_upi_credit.txt | Fi Money (Federal Bank account) | Email (alerts@fi.money — illustrative) | credit | 1,200.00 | 2026-03-10 | 1234 | RAHUL SHARMA (VPA rahul@okhdfcbank) | 512345678901 | 8,765.43 | Fintech email layout; credit from a person; account closed by March 2026 shutdown |
| 30_paytm_sms_debit.txt | Paytm Payments Bank | SMS (VM-PAYTMB-S) | debit | 150.00 | 2026-03-12 | 1234 | merchant@paytm | 123456789012 | 2,345.67 | Payments-bank wording; historical (licence cancelled April 2026) |
| 31_au_email_upi_debit.txt | AU Small Finance Bank | Email (cbsalerts@au.bank.in) | debit | 113.00 | 2026-12-29 | 2996 | MR KISHAN SINGH | 672997956675 | 2,269.43 | AU email alert; dd-MMM-yyyy; UPI/DR/ref/merchant/N |
| 32_au_email_upi_merchant.txt | AU Small Finance Bank | Email (cbsalerts@au.bank.in) | debit | 25.00 | 2026-12-29 | 2996 | NESCAFE RESTAURANT | 636304754769 | 2,194.43 | Merchant at end of UPI segment, no trailing suffix |
| 33_au_email_upi_bank_suffix.txt | AU Small Finance Bank | Email (cbsalerts@au.bank.in) | debit | 529.00 | 2026-12-29 | 2996 | Bilinkit | 636305910967 | 1,665.43 | Merchant followed by bank/suffix segments |

Amounts and balances are shown with Indian digit grouping where the alert itself uses
it. Dates in this table are ISO (YYYY-MM-DD) regardless of the alert's own format.

## Fixtures with special expected behaviour

- **05_hdfc_sms_balance_only.txt** — not a transaction. There is no debit/credit verb.
  The importer must reject or ignore it; it must never create an entry from an
  "available balance" figure.
- **06_hdfc_email_duplicate_of_01.txt** — the same economic transaction as fixture 01,
  delivered by email with different wording and a different mask (`ending 4321` vs
  `**4321`). A correct importer creates one entry for the pair, using the UPI
  reference `615223456789`, not two.
- **08_icici_sms_multi_transaction.txt** — one SMS, two transactions (`debited` from
  XX1234 and `credited` to XX5678). It must be split into two transactions or parked
  for review; it must never be imported as a single debit of ₹3,000.
- **15_idfc_sms_inr_debit_no_last4.txt** — has no usable account suffix and an
  ambiguous `06/08/25` date. Expected reading is 6 August 2025 (Indian dd/MM order)
  and `account_last4 = null`, so the alert should land unmatched, not guessed.
- **13_axis_email_card_table_html.txt** — the amount is `INR 730` (no paise) and the
  body is an HTML table; it must survive tag stripping and find "Transaction Amount".
- **04_hdfc_email_card_bill_payment.txt** and **09_icici_email_card_payment_received.txt**
  — card-bill payments, not purchases. They are real cash movements but must not be
  counted as spending a second time alongside the card purchases they settle.

## Known coverage gaps

- Only plain-text and inline-HTML fixtures are included. Real bank emails also carry
  tracking pixels, remote images, base64 parts and forwarded-message headers; the
  importer's HTML-to-text step must drop those (see the Axis HTML fixture for a
  minimal case).
- Hindi/regional-language SMS alerts are not included.
- Statement emails and monthly summaries are deliberately not included: they are not
  per-transaction alerts and should be ignored by the importer.
