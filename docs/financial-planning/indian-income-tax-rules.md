# Indian income tax rules for an in-app calculator

**Status:** research document, 28 November 2026.
**Audience:** the owner (plain language first) and the engineer who builds the calculator.
**Scope:** the personal income tax rules this app needs for **FY 2025-26 (AY 2026-27)** and
**FY 2026-27 (tax year 2026-27)**, the deductions and capital-gains rules that decide a
household's bill, a tax-saving table, worked examples that double as test cases, and a proposed
versioned data structure and pure-Ruby calculator API.

This is research, not tax, legal or investment advice. Rates and limits change every February;
every figure states how it was verified and anything uncertain is marked. The app should present
its output as an **estimate**, keep the "a chartered accountant must review this" language, and
never file, recommend a product or place an order. Section 0 is the plain-English summary.

**Confidence labels**

| Label | Meaning |
| --- | --- |
| Official | Read in a Government of India document: Finance Bill/Act, Explanatory Memorandum, Budget speech, PIB, or the Income Tax Department e-filing portal. |
| Secondary | A credible professional source (TaxGuru, CAclubindia, Zerodha Varsity, a national newspaper), cross-checked with at least one other. Fine for mechanics; re-check before shipping a number. |
| Unverified | Plausible but not confirmed. The calculator must flag, ask, or omit rather than guess. |

Web sources were opened on **28 November 2026**. Government PDFs came from
[indiabudget.gov.in](https://www.indiabudget.gov.in/) and the
[e-filing portal](https://www.incometax.gov.in/); the CBDT's main site blocks automated access,
so a few items rely on secondary reporting and say so.

---

## Contents

0 Short version. 1 Person, year and residence. 2 Rates and reliefs. 3 Deductions.
4 Capital gains. 5 Losses. 6 TDS, advance tax and filing. 7 Inputs. 8 Optimisation.
9 Data structure and API. 10 Worked examples. 11 Tests. 12 Sources. 13 Glossary.

---

## 0. The short version

India taxes personal income under two side-by-side rule sets, and the taxpayer picks one each
year. The **new regime** (default since FY 2023-24) has lower slabs and a big "no tax below
₹12 lakh" rebate, but gives up almost every deduction. The **old regime** has higher rates but
allows 80C, health insurance, home-loan interest, HRA and the rest. The calculator's core job is
to add up income, apply a regime, and show both results.

1. **The rates did not change.** Budget 2026 left the new-regime slabs, the ₹12 lakh rebate and
   the ₹75,000 standard deduction untouched; the old-regime slabs are also unchanged. The
   Finance Bill 2026 memorandum says there is "no change proposed in tax rates" for either year
   ([memorandum](https://www.indiabudget.gov.in/doc/memo.pdf)).
2. **The law underneath changed.** The **Income-tax Act, 2025** replaced the 1961 Act from
   **1 April 2026**. PIB describes it as a simplification that does not alter tax policy, and the
   Finance Bill 2026 confirms the same slab rates under the new Act's section 202
   ([PIB, 1 Apr 2026](https://www.pib.gov.in/PressReleasePage.aspx?PRID=2248005)). FY 2025-26 is
   assessed under the 1961 Act (87A, 80C, 115BAC); FY 2026-27 under the 2025 Act (156, 202,
   196-198). Same money, different section numbers: key the code on concepts and years.
3. **New regime in one line:** no tax up to ₹12,00,000 total income (₹12,75,000 salary, thanks
   to the ₹75,000 standard deduction); 5/10/15/20/25/30% slabs above that; marginal relief just
   above ₹12 lakh; surcharge from ₹50 lakh capped at 25%; 4% cess.
4. **Old regime in one line:** ₹2,50,000 basic exemption (₹3,00,000 at 60, ₹5,00,000 at 80),
   5/20/30% slabs, ₹50,000 standard deduction, ₹12,500 rebate only up to ₹5 lakh total income,
   the full deduction menu; surcharge up to 37%; 4% cess.
5. **Capital gains are a separate calculation** in both regimes: listed Indian shares/equity
   funds held 12 months or less at 20%; held longer at 12.5% above ₹1.25 lakh a year. Debt funds
   at slab. Property, gold, unlisted shares and foreign shares have their own periods and rates.
6. **Recently changed, must not be missed:**
   - **HRA metro list:** the Income-tax Rules, 2026 reportedly add Bengaluru, Hyderabad, Pune
     and Ahmedabad to the 50%-of-salary list from FY 2026-27 (eight cities). **Secondary** —
     verify before shipping.
   - **SGB exemption tightened from FY 2026-27:** redemption at maturity is exempt only if the
     bond was bought at original issue and held continuously to maturity (Budget 2026 memo).
   - **Buyback proceeds become capital gains from FY 2026-27** (not dividend), with extra tax
     for promoters; STT on futures/options rose from 1 April 2026 (same memo).
7. **The app already holds most inputs.** TaxProfile stores the regime and five declared
   deductions; CapitalGainsEstimate computes per-person taxable gains with set-off and the
   ₹1.25 lakh exemption. The calculator in section 9 consumes both rather than duplicating them.
8. **Never guess.** Missing age, residence days, purchase dates, rent or foreign holdings produce
   "not enough data", exactly as the rest of the planning module does.

---

## 1. Person, year and residence

**For the owner:** tax is assessed per person, not per household. The year is April to March, and
where you were resident changes which reliefs apply.

### 1.1 One PAN, one return
Keep the existing model: one TaxProfile per user per family, nothing summed across people. A
"household tax" card may show two people side by side but must compute two separate returns,
because slabs, rebates and surcharge apply person by person. Unassigned accounts stay
"unassigned", not folded into someone else's return.

### 1.2 Financial year, assessment year, tax year
| Label | Meaning | Example |
| --- | --- | --- |
| Financial year (FY) | Year income is earned, 1 Apr to 31 Mar | FY 2026-27 |
| Assessment year (AY) | Following year, when the return is filed (1961 Act) | FY 2025-26 = AY 2026-27 |
| Tax year | The 2025 Act's replacement for both | FY 2026-27 = tax year 2026-27 |

Store and display the **financial year**. FY 2025-26 uses the 1961 Act; FY 2026-27 uses the 2025
Act. Rates are identical, citations and section numbers differ — hence the law field in the
config.

### 1.3 Residence status
Decided by days of stay (section 6, 1961 Act; concept unchanged in the 2025 Act):

- **ROR:** resident in at least 2 of the 10 preceding years **and** present 730+ days in the 7
  preceding years.
- **RNOR:** resident but fails one of those tests.
- **NR:** under 182 days and fails the 60-day/365-day test.
- **Deemed resident:** Indian citizen with Indian income above ₹15 lakh not liable to tax
  elsewhere (s.6(1A)).

| Rule | ROR | RNOR | NR |
| --- | --- | --- | --- |
| 87A rebate | Yes | Yes (resident) | No |
| Basic-exemption adjustment vs STCG/LTCG (4.10) | Yes | Yes | No |
| Chapter VI-A deductions | Yes | Yes | Generally no |
| Schedule FA foreign-asset disclosure | Yes | Yes | No |

The day-count mechanics are **Official**; the RNOR rebate detail is **Secondary** (the Act says
"resident individual", and RNOR is a resident). Ask for residence explicitly; do not infer it
from the family's country.

### 1.4 Age bands (old regime only)
Basic exemption: below 60 ₹2,50,000; 60-79 ₹3,00,000; 80+ ₹5,00,000. The new regime uses the same
₹4,00,000 first slab for every age. Store date of birth, derive the band per year.

### 1.5 Choosing a regime
The new regime is the default. Non-business taxpayers opt out in the return itself, every year,
if filed by the due date. Business/profession taxpayers opt out with **Form 10-IEA** by the due
date; they can switch back to the new regime only once in a lifetime, in a later year. A salary
intimation to the employer is not itself the legal opt-out.

**Official:** [e-filing regime FAQs](https://www.incometax.gov.in/iec/foportal/help/new-tax-vs-old-tax-regime-faqs),
1961 Act ss.115BAC and 139(1). Caution: that FAQ page is **stale** (it still says the new-regime
standard deduction is ₹50,000); trust the slab page and the Finance Act.

---

## 2. Rates, rebate, surcharge, cess and marginal relief

**For the owner:** slabs charge only the income inside each band. The rebate is a discount from
the bill, not from income. Surcharge is extra tax for high incomes; cess is 4% of everything.

### 2.1 New-regime slabs (both years, identical)
| Total income | Rate |
| --- | --- |
| Up to ₹4,00,000 | Nil |
| ₹4,00,001 - ₹8,00,000 | 5% |
| ₹8,00,001 - ₹12,00,000 | 10% |
| ₹12,00,001 - ₹16,00,000 | 15% |
| ₹16,00,001 - ₹20,00,000 | 20% |
| ₹20,00,001 - ₹24,00,000 | 25% |
| Above ₹24,00,000 | 30% |

**Official:** Finance Bill 2026 memorandum reproduces these under s.115BAC(1A) for AY 2026-27
and s.202 for tax year 2026-27; the e-filing slab page (reviewed 09-Jul-2026) shows the same.

### 2.2 Old-regime slabs (both years, identical)
| Total income | Below 60 | 60-79 | 80+ |
| --- | --- | --- | --- |
| Up to basic exemption | Nil | Nil | Nil |
| Exemption to ₹5,00,000 | 5% | 5% | - |
| ₹5,00,001 - ₹10,00,000 | 20% | 20% | 20% |
| Above ₹10,00,000 | 30% | 30% | 30% |

**Official:** Finance Bill 2026 First Schedule, Part I-A (1961 Act) and Part I-B (2025 Act).

### 2.3 Standard deduction and family pension
| Item | New regime | Old regime |
| --- | --- | --- |
| Standard deduction from salary/pension (s.16(ia)) | ₹75,000 | ₹50,000 |
| Family pension deduction (s.57(iia)) | ₹25,000 | ₹15,000 or one-third, whichever is less |

**Official:** Budget 2024-25 memorandum. The standard deduction is capped at the salary amount
and is not available against interest, dividend, rent or capital gains.

### 2.4 Section 87A rebate
| Regime | Maximum rebate | Total-income ceiling | Who |
| --- | --- | --- | --- |
| New | ₹60,000 | ₹12,00,000 | Resident individual |
| Old | ₹12,500 | ₹5,00,000 | Resident individual |

1. It reduces **tax**, before surcharge and cess.
2. The ceiling is tested on **total income**, including special-rate gains. The rebate itself
   can only reduce tax on **normal-rate** income; tax on 111A/112/112A, lottery or VDA is
   outside it.
3. **New-regime marginal relief:** above ₹12,00,000, tax (before cess) cannot exceed the excess
   over ₹12,00,000. With E = total income − ₹12,00,000, tax = min(slab tax, E). Relief binds
   until E = ₹70,588.24, i.e. total income about **₹12,70,588**.
4. **Old regime has no marginal relief:** crossing ₹5,00,000 by one rupee withdraws the whole
   ₹12,500 rebate. Warn about this cliff.
5. Resident individuals only, in both regimes.

**Official:** slab page figures; marginal-relief design in the Budget 2025-26 memorandum. The
2025 Act renumbers this to **s.156** — **Secondary** mapping.

### 2.5 Surcharge
| Total income | New regime | Old regime |
| --- | --- | --- |
| Up to ₹50,00,000 | Nil | Nil |
| ₹50,00,001 - ₹1,00,00,000 | 10% | 10% |
| ₹1,00,00,001 - ₹2,00,00,000 | 15% | 15% |
| ₹2,00,00,001 - ₹5,00,00,000 | 25% | 25% |
| Above ₹5,00,00,000 | 25% (capped) | 37% |

Surcharge on tax attributable to 111A/112/112A income and dividend is **capped at 15%**
(**Official:** Finance Bill 2026 First Schedule Paragraph F and memorandum clause 3.1). The new
regime never charges 37%.

**Marginal relief** applies at every threshold: tax + surcharge cannot exceed the tax + surcharge
at the threshold plus income above it. Worked check, new regime, salary ₹51,00,000 (total income
₹50,25,000): slab tax ₹10,87,500; surcharge at 10% would be ₹1,08,750; cap = tax at ₹50,00,000
(₹10,80,000) + ₹25,000 = ₹11,05,000; relief brings surcharge to ₹17,500; cess ₹44,200; **total
₹11,49,200**. Relief bands end near total income ₹51.61 lakh, ₹1.0197 crore and ₹2.0893 crore
(new regime), and above ₹5 crore in the old regime. Implement the general cap rule, not these
end points.

### 2.6 Cess
4% of (tax after rebate + surcharge), both regimes and years, no marginal relief. **Official:**
Finance Bill 2026 memorandum.

### 2.7 Effective marginal rates
| New regime total income | Marginal rate | Old regime total income | Marginal rate |
| --- | --- | --- | --- |
| Up to ₹12,00,000 | 0% | Up to ₹5,00,000 | 0% |
| ₹12,00,000 - ₹12,70,588 | ~104% (relief zone) | ₹5,00,000 - ₹10,00,000 | 20.8% |
| ₹12,70,588 - ₹16,00,000 | 15.6% | ₹10,00,000 - ₹50,00,000 | 31.2% |
| ₹16,00,000 - ₹20,00,000 | 20.8% | ₹50,00,000 - ₹1,00,00,000 | 34.32% |
| ₹20,00,000 - ₹24,00,000 | 26.0% | ₹1,00,00,000 - ₹2,00,00,000 | 35.88% |
| ₹24,00,000 - ₹50,00,000 | 31.2% | ₹2,00,00,000 - ₹5,00,00,000 | 39.0% |
| ₹50,00,000 - ₹1,00,00,000 | 34.32% | Above ₹5,00,00,000 | 42.744% |
| ₹1,00,00,000 - ₹2,00,00,000 | 35.88% | | |
| Above ₹2,00,00,000 | 39.0% | | |

These ignore the narrow 104% relief bands just above each surcharge threshold. Special-rate top
rates: **14.95%** on 112A LTCG (12.5% × 1.15 × 1.04), **23.92%** on 111A STCG (20% × 1.15 ×
1.04), **14.95%** on other s.112 long-term gains. Test these.

**Rounding and presentation.** Section 288B rounds total income and tax payable to the nearest ₹10. Compute in exact paise,
round once at the end. Show "tax before cess", "surcharge", "cess" and "total" separately, with
the regime and financial year, and the words "estimate only". Never show a "tax saved" figure
that assumes a deduction the household has not made; hypothetical savings belong in a separate
panel with the assumption printed.

---

## 3. Old-regime deductions and salary exemptions

**For the owner:** a deduction reduces the income you are taxed on; an exemption keeps income
out of the return. The old regime is the only one with most of these. The new regime keeps only
the standard deduction, the employer's NPS contribution and a few small items. An advertised
"tax saving" product does not by itself create a deduction.

Limits are the same for FY 2025-26 and FY 2026-27. "Old only" means unavailable in the new
regime.

### 3.1 Salary exemptions and allowances
| Item | Limit / formula | Regime | Conditions to check |
| --- | --- | --- | --- |
| Standard deduction | ₹75,000 new / ₹50,000 old, capped at salary | Both | Salary/pension only |
| HRA, s.10(13A) + Rule 2A | Least of: actual HRA; rent − 10% of salary; 50% of salary in a metro city, 40% elsewhere | Old only | Must genuinely rent and live there; own house in the same city gives nothing; salary = basic + DA (if DA counts for retirement) + fixed-% commission; compute period-wise if salary/rent changes; landlord PAN if rent > ₹1,00,000/year |
| HRA metro list | FY 2025-26: Delhi, Mumbai, Kolkata, Chennai (50%); others 40% | Old only | From FY 2026-27 the Rules 2026 reportedly add Bengaluru, Hyderabad, Pune, Ahmedabad — **Secondary, verify** |
| LTA, s.10(5) + Rule 2B | Actual fare (economy air, AC-2 rail, deluxe bus) for self and family; 2 journeys per 4-calendar-year block | Old only | Block 2026-2029 (previous 2022-2025); one unused journey carries into the first year of the next block; actual travel only, domestic, no cash |
| Gratuity, s.10(10) | Up to ₹20,00,000 lifetime (non-government); government fully exempt | Both | Retirement/termination only |
| Leave encashment, s.10(10AA) | Up to ₹25,00,000 (non-government); government fully exempt | Both | Lifetime cap; retirement only |
| Commuted pension, s.10(10A) | Government full; others part per rules | Both | Needs commuted value and gratuity status |
| VRS compensation, s.10(10C) | Up to ₹5,00,000 | Both | Specified schemes |
| Professional tax, s.16(iii) | Actual professional tax paid, capped at ₹2,500/year | Old only | State-specific; some states levy none; a salary deduction, not Chapter VI-A |
| Entertainment allowance, s.16(ii) | Least of actual, ₹5,000, 20% of basic salary | Old only | Government employees only |
| Family pension, s.57(iia) | ₹25,000 new / ₹15,000 old (or one-third, whichever is less) | Both | Other sources, not salary |

HRA is the item most often got wrong: the "rent minus 10% of salary" limb frequently binds, so a
metro reclassification changes nothing; it matters only when the percentage-of-salary limb is
smallest. Test both.

### 3.2 Chapter VI-A deductions
| Section | Covers | Limit | Regime | Conditions / caveats |
| --- | --- | --- | --- | --- |
| 80C | Life premium, EPF/PPF, ELSS, NSC, tuition (max 2 children), home-loan principal, 5-year deposits, sukuks | ₹1,50,000 combined with 80CCC and 80CCD(1) | Old only | Paid during the year; some items lock in; life premium capped at 10% of sum assured for policies issued after 1 Apr 2012 |
| 80CCC | Pension/annuity premium (LIC or other insurer) | Within the ₹1,50,000 ceiling | Old only | Pension is taxable later |
| 80CCD(1) | Own NPS Tier-1 contribution | 10% of salary (basic + DA) for most employees, within the ₹1,50,000 ceiling | Old only | Government employees may have a different percentage cap — verify |
| 80CCD(1B) | Additional NPS | ₹50,000 | Old only | Over and above the 80C ceiling; Tier-1; also NPS Vatsalya from FY 2025-26 |
| 80CCD(2) | **Employer's** NPS contribution | 14% of salary in the new regime for all employers; old regime 10% private, 14% government | **Both** | The one large deduction surviving in the new regime; not a perquisite |
| 80CCH | Agniveer Corpus Fund | Actual | Both | Agniveer only |
| 80D | Health insurance; preventive check-up; uninsured senior medical costs | Self/spouse/children ₹25,000 (₹50,000 if any is 60+); parents separately ₹25,000/₹50,000; check-up ₹5,000 within; senior medical ₹50,000 within | Old only | Premium by cheque/electronic mode, not cash; parents need not be dependent; separate buckets |
| 80DD | Disabled dependent maintenance/treatment | ₹75,000; ₹1,25,000 severe (80%+) | Old only | Flat; Form 10-IA for autism/cerebral palsy/multiple disability; UDID |
| 80DDB | Specified diseases, self or dependent | ₹40,000; ₹1,00,000 if patient 60+ | Old only | Specialist prescription; reduced by insurance reimbursement |
| 80E | Education-loan interest, self or relative | Full interest, 8 years | Old only | Loan from a financial institution/approved charitable institution, not a relative; principal not deductible; higher education |
| 80EE | First-home loan interest | ₹50,000 | Old only | Sanctioned 1 Apr 2016 - 31 Mar 2017; loan ≤ ₹35,00,000; property ≤ ₹50,00,000 |
| 80EEA | Additional first-home interest | ₹1,50,000 | Old only | Sanctioned 1 Apr 2019 - 31 Mar 2022; stamp value ≤ ₹45,00,000; no 80EE; only after 24(b) is exhausted |
| 80EEB | Electric-vehicle loan interest | ₹1,50,000 | Old only | Sanctioned 1 Apr 2019 - 31 Mar 2023 |
| 80G | Donations | 100% or 50%; "with limit" categories capped at 10% of adjusted gross total income; cash above ₹2,000 not eligible | Old only | Verify institution and category; keep receipt and 80G certificate |
| 80GG | Rent where no HRA | Least of ₹5,000/month, 25% of total income, rent − 10% of total income | Old only | Not with HRA; self-employed or no-HRA employees; Form 10BA |
| 80TTA | Savings-bank interest | ₹10,000 | Old only | Below 60; not fixed deposits |
| 80TTB | Senior-citizen deposit interest | ₹50,000 | Old only | 60+; replaces 80TTA for that person |
| 80U | Self with disability | ₹75,000; ₹1,25,000 severe | Old only | Flat; certificate/UDID |

**Official:** e-filing deduction page (reviewed 09-Jul-2026) and the
[80G FAQ](https://www.incometax.gov.in/iec/foportal/sites/default/files/2025-12/FAQs_80G_Section_mentioned_(final)_to_upload.pdf).
The 14% employer-NPS rule under the new regime is Official in the Budget 2024-25 memorandum.

### 3.3 House property, s.24(b)
| Property | Interest allowed | Loss set-off |
| --- | --- | --- |
| Self-occupied | ₹2,00,000 (old only; nil new) | Against other heads, capped ₹2,00,000/year |
| Let-out | Actual, no cap (both regimes) | Old: against other heads capped ₹2,00,000/year, balance carried 8 years. New: interest allowed but loss cannot be set off or carried forward |

Pre-construction interest is allowed in five equal annual instalments from the year of
acquisition/construction; the calculator needs the possession date and interest paid.

### 3.4 New-regime short list
Only these survive for a salaried individual: standard deduction ₹75,000; family pension
₹25,000; employer NPS 80CCD(2) at 14%; 80CCH; and interest on a **let-out** property (without
loss set-off). Everything else above is old-regime only. A UI that accepts 80C in the new regime
must show it as ignored, not add it.

### 3.5 Ordering rules
1. Salary exemptions and standard deduction first, then Chapter VI-A against gross total income,
   then special-rate income and rebates.
2. 80C + 80CCC + 80CCD(1) share ₹1,50,000; 80CCD(1B) is a separate ₹50,000.
3. 80D self and parent buckets are separate; the check-up is within the bucket.
4. 80G "with limit" categories cap at 10% of adjusted GTI after other deductions; cash above
   ₹2,000 disallowed.
5. 80TTA and 80TTB are alternatives per person; 80GG and HRA are alternatives.
6. Deductions cannot create a loss or exceed the relevant income; reimbursed expenses cannot be
   claimed again; one payment, one deduction.

---

## 4. Capital gains

**For the owner:** selling an asset can produce a gain taxed at a special rate. Holding period
decides short or long; each asset class has its own rule. The new regime does not change these
rates. Losses have their own set-off rules, and long-term listed-equity gains up to ₹1.25 lakh a
year are exempt.

### 4.1 Why it is a separate calculation
Gains are charged under special sections, not slab rates. The calculator must split by asset and
holding period, apply set-off and the ₹1.25 lakh exemption, compute normal and special-rate tax
separately, add surcharge with the 15% cap, then cess, and never apply the 87A rebate to the
special-rate tax. Gains still count in **total income** for surcharge thresholds and the 87A
ceiling — which is why a small salary plus a large LTCG can lose the rebate.

### 4.2 Holding periods and rates (transfers on/after 23 July 2024)
| Asset | Long-term after | Short-term | Long-term |
| --- | --- | --- | --- |
| Listed Indian equity (STT paid), equity-oriented funds (65%+ domestic equity), business-trust units | 12 months | 20% (s.111A / new s.196) | 12.5% above ₹1.25 lakh aggregate/year (s.112A / new s.198) |
| Other listed securities: bonds, debentures (listed units other than equity-oriented funds follow the 24-month unit rule) | 12 months | Slab | 12.5%, no indexation (s.112 / new s.197) |
| Unlisted shares | 24 months | Slab | 12.5%, no indexation |
| Immovable property | 24 months | Slab | 12.5%, no indexation; pre-23-Jul-2024 option below |
| Physical gold, gold ETFs, gold fund-of-funds | 24 months | Slab | 12.5%, no indexation |
| Sovereign Gold Bonds | 12 months (listed) | Slab | Maturity redemption exempt if conditions met; secondary sale 12.5% |
| Specified mutual funds (debt) acquired on/after 1 Apr 2023; MLDs; unlisted bonds/debentures | Always short-term | Slab regardless of holding (s.50AA) | - |
| Foreign shares/ETFs | 24 months | Slab | 12.5%, no indexation, **no ₹1.25 lakh exemption** |
| VDA/crypto | - | 30% flat, no loss set-off, 1% TDS | - |

**Debt-fund threshold:** "specified mutual fund" means more than 35% in debt and money-market
instruments; from **1 April 2026** the threshold is **more than 65%**, and a fund-of-funds
investing 65%+ in such a fund is covered (Finance (No.2) Bill 2024 clause 21; Budget 2024-25
memo). That is why gold ETFs and some FoFs are not specified funds from FY 2026-27 and get
24-month long-term treatment.

**Legacy debt funds:** units acquired **before 1 April 2023** are outside s.50AA; long-term
after 24 months at 12.5% without indexation, short-term at slab. This is a classic grey area —
flag it and ask for the purchase date.

**₹1.25 lakh exemption:** aggregate per person per year across 112A gains, not per trade or
broker; unused exemption is not carried forward, and losses cannot increase it.

**Grandfathering:** listed equity acquired before 1 February 2018 uses the higher of actual cost
and 31-Jan-2018 fair value, capped at sale price. Only relevant if pre-2018 lots are imported.

**Buyback:** from FY 2026-27 consideration is taxed as capital gains, not dividend, and the cost
of extinguished shares is a capital loss (Budget 2026 memo). Holding-period and rate mechanics
need confirmation before treating a buyback as an ordinary sale.

### 4.3 Rebate and gains: the trap
The 87A rebate applies only to normal-rate tax:

| Case | Normal income | Taxable LTCG | Total income | Slab tax | Rebate | LTCG tax | Total before cess |
| --- | --- | --- | --- | --- | --- | --- | --- |
| A | ₹8,00,000 | ₹4,00,000 | ₹12,00,000 | ₹20,000 | ₹20,000 | ₹50,000 | ₹50,000 |
| B | ₹11,25,000 | ₹4,00,000 | ₹15,25,000 | ₹52,500 | Nil | ₹50,000 | ₹1,02,500 |

Case A: total income is exactly ₹12 lakh, but the rebate cannot touch the LTCG tax, so the bill
is ₹50,000 plus ₹2,000 cess. Case B: including the gain pushes total income over the ceiling, so
even the slab tax loses the rebate.

### 4.4 Real estate: the pre-23-July-2024 option
For land/buildings **acquired before 23 July 2024** and transferred on/after that date by a
resident individual or HUF, tax is the lower of 12.5% without indexation and 20% with
indexation. Property acquired on/after 23 July 2024 gets only 12.5% without indexation.
**Secondary:** CAclubindia and the Economic Times reported the amendment; the Finance (No.2)
Bill 2024 as introduced does not show the final proviso, so cite the Act as passed. The
calculator needs the acquisition date and indexed cost (CII). Check stamp-duty value: if
consideration is below stamp value, stamp value is generally taken as consideration (s.50C),
subject to the 110% tolerance band.

### 4.5 Gold and Sovereign Gold Bonds
Physical gold and jewellery: long-term after 24 months at 12.5%; short-term at slab. Gold ETFs
and gold FoFs: 24 months at 12.5%. SGB interest is taxable at slab; redemption at maturity is
exempt, but from **FY 2026-27** only if subscribed at original issue and held continuously to
maturity — a secondary-market buyer redeeming at maturity loses it (Budget 2026 memo;
**Official**). Sale on the exchange before maturity is a listed-security gain (12 months, 12.5%
long-term, slab short-term). Key the rule to the financial year.

### 4.6 Foreign shares and INR conversion
Foreign shares are not "listed securities" for the Indian holding-period rule (that refers to a
recognised exchange in India), so long-term is **24 months**; LTCG 12.5% without indexation, STCG
at slab, **no ₹1.25 lakh exemption** (**Secondary:** Zerodha Varsity and broker guides agree).

1. Convert sale proceeds and cost separately into INR at the SBI telegraphic transfer buying
   rate under Rule 115. For capital gains the rule points to the last day of the month preceding
   the transaction month; practitioners commonly use that date for purchase and sale. State the
   method; never mix methods silently.
2. Dividends are taxed at slab; claim foreign tax credit through Form 67 and the treaty.
3. Schedule FA disclosure is mandatory for ROR taxpayers holding foreign shares, even with no
   income.
4. If no reliable exchange rate is available, show "not enough data"; never use today's rate.

### 4.7 What the app already does
CapitalGainsEstimate already applies the per-owner split, short-first set-off, long-term-loss
rules, the ₹1.25 lakh exemption and carried-forward losses, and it estimates the taxable gain,
not the tax. The calculator should consume that output and add rates, rebate interaction,
surcharge and cess — not duplicate the FIFO engine.

---

## 5. Loss set-off and carry-forward

**For the owner:** a loss can reduce a gain of the same kind, never your salary. Short-term
capital losses are flexible; long-term losses only reduce long-term gains. Carry-forward lasts
eight years and needs a timely return.

| Loss | Same-year set-off | Carry forward | Years |
| --- | --- | --- | --- |
| Short-term capital loss | STCG, then LTCG | Capital gains only | 8 |
| Long-term capital loss | LTCG only | Capital gains only | 8 |
| House property loss | Any head except capital gains, capped ₹2,00,000 | House property income | 8 |
| Business loss (non-speculative) | Any head except salary | Business income | 8 |
| Speculative business loss | Speculative income | Speculative income | 4 |
| Specified-business loss (s.35AD) | Specified business | Same business | Indefinite |

1. Order: within the head, across heads, then the ₹1.25 lakh exemption.
2. Capital losses never reduce salary, interest, rent or business income.
3. Carry-forward needs a timely return (s.80, 1961 Act); belated returns forfeit it.
4. Show unusable losses as "carried forward"; never net them away silently.
5. House-property loss cap is ₹2,00,000 against other heads; under the new regime let-out
   interest is allowed but the loss cannot be set off or carried forward.
6. The ₹1.25 lakh exemption is applied after set-off (the app's convention and the common
   reading; flag it for CA review).

---

## 6. TDS, advance tax and filing

**For the owner:** most salaried people have already paid through the employer (TDS). Other
income may require advance tax in four instalments; a shortfall attracts 1% interest a month.
"Balance due" is total tax minus TDS and advance tax already paid.

### 6.1 TDS thresholds that matter
| Section | Payment | Threshold | Rate |
| --- | --- | --- | --- |
| 192 | Salary | No threshold; average rate | Slab |
| 194A | Bank/co-op/post-office interest | ₹50,000; ₹1,00,000 senior | 10% |
| 194A | Interest from other payers | ₹10,000 | 10% |
| 194 | Dividend | ₹10,000 | 10% |
| 194K | Mutual-fund unit income | ₹10,000 | 10% |
| 194J | Professional/technical fees | ₹50,000 | 10% |
| 194-IB | Rent paid by individual/HUF | ₹50,000/month | 2% |
| 194-IA | Immovable-property purchase | ₹50,00,000 | 1% |
| 194Q | Goods purchase (business) | ₹50,00,000 | 0.1% |
| 194T | Payments to partners | ₹20,000 | 10% |

Interest, dividend and professional-fee thresholds rose on 1 April 2025 (Budget 2025-26 memo).
TCS on foreign remittances under LRS is 20% above ₹10,00,000, or 2% for education/medical
(Budget 2025-26). TDS is a prepayment: show it as a credit and reconcile with 26AS/AIS.

### 6.2 Advance tax
- Payable if the year's tax is **₹10,000 or more** (s.208, 1961 Act; s.404, 2025 Act —
  **Official** via the e-filing Tax Payments FAQ).
- Resident senior citizens with no business income are exempt.
- Instalments: **15% by 15 June, 45% by 15 September, 75% by 15 December, 100% by 15 March**;
  presumptive taxpayers pay 100% by 15 March.
- Interest: **234B** 1%/month below 90% of assessed tax; **234C** 1%/month for three months
  on the first three instalments and for one month on the last. Under the 2025 Act these are
  ss.424 and 425.
- Show a schedule ("by 15 Dec you should have paid X; you have paid Y"); do not compute 234C in
  rupees without payment dates.

### 6.3 Filing forms and dates
| Situation | Form |
| --- | --- |
| Salary/pension, one house, other income, total income ≤ ₹50 lakh, 112A LTCG ≤ ₹1.25 lakh | ITR-1 |
| Capital gains above ITR-1 limits, foreign assets, unlisted shares, or total income > ₹50 lakh | ITR-2 |
| Business or profession | ITR-3 |
| Presumptive business/profession (44AD/44ADA/44AE) | ITR-4 |

Non-audit individuals: **31 July**; Budget 2026 proposed ITR-1/2 by 31 July and non-audit
business/trust by 31 August, and extending the revised-return window to **31 March** with a
nominal fee. Belated/updated returns carry fees and interest, and a belated return loses loss
carry-forward. Reconcile Form 16, 16A/26AS/AIS, Form 67 (foreign tax credit), 10-IEA and 12BB.

---

## 7. Inputs the calculator needs

**For the owner:** the calculator is only as good as the facts entered. Ask for the smallest set
that changes the answer, explain why, and show "not enough data" where a line cannot be computed.

| Group | Inputs | Why it matters |
| --- | --- | --- |
| Person | Date of birth, residence status, PAN (optional) | Age band, rebate, Schedule FA |
| Regime | Chosen regime or "compare both" | Drives the comparison |
| Salary | Gross, basic + DA, HRA received, rent paid, city, LTA claimed/travelled, professional tax, entertainment allowance, employer type, pension/gratuity, ESOP/RSU perquisites | Standard deduction, HRA, LTA, 16(ii)/(iii), 80CCD(2), perquisite tax |
| House property | Self-occupied or let-out, rent, municipal taxes, loan-interest certificate, pre-construction interest, possession date | 24(b) and house-property income |
| Other income | Savings interest, FD/RD interest, dividend, family pension, SGB interest, other | Slab income, 80TTA/80TTB, TDS credits |
| Capital gains | Per lot: asset type, purchase/sale dates, sale value, cost, STT, currency and rate, 31-Jan-2018 FMV if pre-2018, buyback flag, SGB route | Holding period, rate, exemption, set-off, Schedule FA |
| Deductions | 80C receipts, NPS (PRAN, employee/employer split), 80D policies and ages, 80DD/80DDB/80U certificates, 80E statement, 80G receipts/category, 80GG rent, 80TTA/80TTB interest | Old-regime bill |
| Taxes paid | TDS, advance tax challans, self-assessment tax, TCS | Balance due/refund |
| Foreign | Country, asset, income, foreign tax paid, treaty article | Form 67, DTAA, Schedule FA |
| Data confidence | Which inputs are missing or estimated | Show "not enough data", never a fabricated zero |

TaxProfile (regime plus declared 80C, 80D, NPS, HRA, home-loan interest) and
CapitalGainsEstimate (per-person taxable gains) prefill most of this; mark the rest as "ask".

---

## 8. Tax-saving options, and when they are not worth it

**For the owner:** a deduction is worth its limit multiplied by your marginal rate. At 30%,
₹1,50,000 of 80C saves about ₹46,800; at 20%, about ₹31,200; at 5%, about ₹7,800. A tax saving is
not a reason to buy a bad product, lock money up, or borrow more than needed.

### 8.1 What one rupee of deduction is worth
Value = amount × marginal rate × 1.04 (cess); at 30% that is 31.2 paise per rupee.

| Option | Maximum deduction | 5.2% | 20.8% | 31.2% |
| --- | --- | --- | --- | --- |
| 80C / 80CCC / 80CCD(1) | ₹1,50,000 | ₹7,800 | ₹31,200 | ₹46,800 |
| 80CCD(1B) NPS | ₹50,000 | ₹2,600 | ₹10,400 | ₹15,600 |
| 80D self/family (below 60) | ₹25,000 | ₹1,300 | ₹5,200 | ₹7,800 |
| 80D senior bucket | ₹50,000 | ₹2,600 | ₹10,400 | ₹15,600 |
| 24(b) self-occupied interest | ₹2,00,000 | ₹10,400 | ₹41,600 | ₹62,400 |
| 80TTA | ₹10,000 | ₹520 | ₹2,080 | ₹3,120 |
| 80TTB (senior) | ₹50,000 | ₹2,600 | ₹10,400 | ₹15,600 |
| 80G donation (50% category) | 10% of adjusted GTI | 2.6% of donation | 10.4% | 15.6% |
| 80CCD(2) employer NPS (new regime) | 14% of basic + DA | 14% × 5.2% | 14% × 20.8% | 14% × 31.2% |
| Standard deduction, new vs old | ₹25,000 extra | ₹1,300 | ₹5,200 | ₹7,800 |

### 8.2 Break-even: how much the old regime needs
Assumptions: salaried, no HRA, no capital gains, deductions other than the standard deduction.
"Deductions needed" makes the old-regime bill equal the new-regime bill.

| Gross salary | New-regime tax | Old-regime deductions needed |
| --- | --- | --- |
| ₹10,00,000 | Nil | ₹4,50,000 |
| ₹12,00,000 | Nil | ₹6,50,000 |
| ₹15,00,000 | ₹97,500 | ₹5,44,000 |
| ₹18,00,000 | ₹1,50,800 | ₹6,42,000 |
| ₹20,00,000 | ₹1,92,400 | ₹7,09,000 |
| ₹25,00,000 | ₹3,19,800 | ₹8,00,000 |
| ₹30,00,000 | ₹4,75,800 | ₹8,00,000 |
| ₹50,00,000 | ₹10,99,800 | ₹8,00,000 |
| ₹1,00,00,000 | ₹29,25,780 | ₹8,00,000 |

At **₹12 lakh** the old regime needs ₹6.5 lakh because the new bill is zero, so the old must
also reach the ₹5 lakh rebate ceiling. At **₹15 lakh** the requirement *falls* to ₹5.44 lakh —
the new bill is now positive. From **₹25 lakh** it plateaus at about **₹8 lakh**. These are
indicative, ignore HRA interaction and capital gains, and are not advice.

### 8.3 The optimisation table
| Option | Eligibility | Limit | Regimes | How it saves | When it is NOT worth it |
| --- | --- | --- | --- | --- | --- |
| New regime | Default | - | Both | Lower slabs, ₹12 lakh rebate | Almost never; it is the starting point |
| Old regime | Anyone, annually for non-business | - | Old | Deductions exceed the break-even above | If deductions are below break-even or paperwork is unavailable |
| 80C (EPF, PPF, ELSS, life premium, tuition, home-loan principal) | Individuals/HUFs | ₹1,50,000 | Old only | Up to ₹46,800 at 30% | If it means a low-return endowment/ULIP just for tax; EPF already counts |
| 80CCD(1B) NPS | Tier-1 subscribers | ₹50,000 | Old only | Up to ₹15,600 | If money is needed before 60 |
| 80CCD(2) employer NPS | Salaried with employer NPS | 14% of basic + DA | **Both** | Up to 4.368% of basic + DA at 30% | If it cuts take-home needed for goals; check scheme costs |
| 80D health insurance | Self, family, parents | ₹25,000/₹50,000 per bucket | Old only | Up to ₹15,600 for a senior bucket | Never skip cover to save tax |
| 24(b) self-occupied interest | Owner with home loan | ₹2,00,000 | Old only | Up to ₹62,400 | If the loan is unaffordable; the deduction does not make a bad property good |
| 24(b) let-out interest | Rented property owner | Actual; loss set-off capped ₹2,00,000 | Both (set-off differs) | Up to ₹62,400 on the set-off | If the property is loss-making for years |
| HRA | Salaried, renting | Least of three limbs | Old only | 31.2% of exempt HRA | Fake rent, own house in the same city, or no landlord PAN above ₹1 lakh rent |
| LTA | Salaried, actual travel | 2 journeys per 4-year block | Old only | 31.2% of exempt fare | If you were not going to travel; no cash claims |
| 80TTA / 80TTB | Savings / senior deposits | ₹10,000 / ₹50,000 | Old only | Up to ₹3,120 / ₹15,600 | Not available in the new regime |
| 80G donations | Donors to approved institutions | 50%/100%; 10% cap for some | Old only | 15.6%-31.2% of eligible amount | If the donation is only for tax; verify the institution |
| 80GG rent | No HRA | ₹5,000/month cap | Old only | Up to ₹18,720 at 31.2% | If HRA is available (mutually exclusive) |
| 80E education loan | Higher-education loan | Interest, 8 years | Old only | 31.2% of interest | If the loan is from a relative or not for higher education |
| 80DD/80DDB/80U | Disability/specified disease | Flat or capped | Old only | Up to ₹39,000 / ₹31,200 / ₹39,000 | If the certificate is missing; never overstate |
| 80EE/80EEA/80EEB | Old loans only | ₹50,000 / ₹1,50,000 | Old only | As per slab | New loans do not qualify; check sanction date |
| Loss harvesting | Loss-making lots | No cap on loss | Both (set-off) | Reduces gains by the loss | If costs and price impact exceed the tax saved |

---

## 9. Data structure and calculator API

**For the owner:** the tax rules are data, not code. Each financial year gets its own small
config file. When February's Budget changes a number, edit one file, add a test, ship — no
hunting for a hard-coded 12,00,000.

### 9.1 Principles
1. **Versioned by year:** unknown years raise, never default.
2. **Data in YAML, logic in Ruby:** rates, caps and limits in config/tax/india/YYYY-YY.yml; the
   algorithms (slab walk, rebate, marginal relief, surcharge relief) in Ruby.
3. **Pure and per-person:** no database reads inside; BigDecimal, never Float.
4. **Traceable:** result carries line items, config version, warnings.
5. **Fail soft:** missing/impossible input warns and marks "incomplete"; never fabricates zero.

### 9.2 Config sketch
```yaml
# config/tax/india/2026-27.yml
financial_year: "2026-27"
label: "FY 2026-27 (tax year 2026-27)"
law: income_tax_act_2025
verified_on: 2026-11-28
sources: [finance_bill_2026, budget_2026_memo, efiling_tax_slabs_ay_2026_27]

standard_deduction:   { new_regime: 75000, old_regime: 50000 }
family_pension:       { new_regime: 25000, old_regime: 15000 }
cess: "0.04"

new_regime_slabs: [{ up_to: 400000, rate: "0" }, { up_to: 800000, rate: "0.05" }, { up_to: 1200000, rate: "0.10" }, { up_to: 1600000, rate: "0.15" }, { up_to: 2000000, rate: "0.20" }, { up_to: 2400000, rate: "0.25" }, { up_to: null, rate: "0.30" }]

old_regime_slabs:
  below_60:    [{ up_to: 250000, rate: "0" }, { up_to: 500000, rate: "0.05" }, { up_to: 1000000, rate: "0.20" }, { up_to: null, rate: "0.30" }]
  age_60_79:   [{ up_to: 300000, rate: "0" }, { up_to: 500000, rate: "0.05" }, { up_to: 1000000, rate: "0.20" }, { up_to: null, rate: "0.30" }]
  age_80_plus: [{ up_to: 500000, rate: "0" }, { up_to: 1000000, rate: "0.20" }, { up_to: null, rate: "0.30" }]

rebate_87a:
  new_regime: { max: 60000, income_ceiling: 1200000, marginal_relief: true }
  old_regime: { max: 12500, income_ceiling: 500000, marginal_relief: false }

surcharge:
  new_regime: [{ over: 5000000, rate: "0.10" }, { over: 10000000, rate: "0.15" }, { over: 20000000, rate: "0.25" }]
  old_regime: [{ over: 5000000, rate: "0.10" }, { over: 10000000, rate: "0.15" }, { over: 20000000, rate: "0.25" }, { over: 50000000, rate: "0.37" }]
  special_rate_cap: "0.15"

capital_gains:
  listed_equity:        { months: 12, stcg: "0.20", ltcg: "0.125", exemption: 125000 }
  other_listed:         { months: 12, ltcg: "0.125" }
  unlisted:             { months: 24, ltcg: "0.125" }
  immovable:            { months: 24, ltcg: "0.125", pre_2024_indexation_option: true }
  gold:                 { months: 24, ltcg: "0.125" }
  specified_mutual_fund: { always_short_term: true, debt_threshold: "0.65" }
  foreign_shares:       { months: 24, ltcg: "0.125", exemption: 0 }

deduction_limits:
  section_80c_total: 150000
  section_80ccd_1b: 50000
  section_80ccd_2: { new_regime: "0.14", old_private: "0.10", old_government: "0.14" }
  section_80d: { self_below_60: 25000, self_senior: 50000, parents_below_60: 25000, parents_senior: 50000 }
  section_80dd: { normal: 75000, severe: 125000 }
  section_80ddb: { normal: 40000, senior: 100000 }
  section_80tta: 10000
  section_80ttb: 50000
  section_24b_self_occupied: 200000
  section_80g_cash_cap: 2000
```

### 9.3 Ruby value objects and API
```ruby
# app/models/financial_planning/tax/year_config.rb
module FinancialPlanning
  module Tax
    class YearConfig
      def self.for(financial_year)
        path = Rails.root.join("config/tax/india/#{financial_year}.yml")
        raise UnknownFinancialYear, financial_year unless path.exist?
        new(financial_year, YAML.safe_load_file(path, permitted_classes: [BigDecimal]))
      end

      attr_reader :financial_year, :label, :law, :data

      def initialize(financial_year, data)
        @financial_year, @data = financial_year, data.freeze
        @label, @law = data.fetch("label"), data.fetch("law").to_sym
      end

      def standard_deduction(regime) = decimal(data.dig("standard_deduction", regime.to_s))
      def slabs(regime:, age_band: :below_60) = ...
      def rebate(regime) = ...
      def surcharge_bands(regime) = ...
      def cess = decimal(data.fetch("cess"))
      def deduction_limit(key) = ...

      private
        def decimal(value) = BigDecimal(value.to_s)
    end
  end
end

# app/models/financial_planning/tax/calculator.rb
module FinancialPlanning
  module Tax
    class Calculator
      def initialize(financial_year) = @config = YearConfig.for(financial_year)
      def estimate(input) = ...   # one regime, one person, one year
      def compare(input) = ...    # both regimes, difference, break-even
      def headroom(input) = ...   # unused deduction room and its value
    end
  end
end
```

The input is a Data object of BigDecimal fields: financial_year, regime, residence, age_band,
salary, house_property, other_income, capital_gains, deductions, taxes_paid, foreign_income,
metadata. A missing key means "not provided", not zero, and must surface as :incomplete.

Result fields: gross_total_income, exemptions, standard_deduction, chapter_via_deductions (with
per-section amounts and caps applied), total_income, normal_income, special_income
{ stcg_111a, ltcg_112, ltcg_112a, other_special }, tax_on_normal_income, tax_on_special_income,
rebate_87a, marginal_relief_87a, surcharge, surcharge_marginal_relief, cess, total_tax,
taxes_paid, balance_due, effective_rate, marginal_rate, warnings, config_version.

### 9.4 Algorithm order (must be exact)
1. Compute each head: salary (exemptions and standard deduction), house property, business,
   capital gains (already split), other sources.
2. Apply Chapter VI-A (old regime except the short new-regime list), respecting shared ceilings
   and the 80G 10% cap.
3. Round total income to ₹10 for presentation only; keep exact figures internally.
4. Split normal-rate and special-rate income.
5. Slab-walk normal income; apply the 87A rebate (capped, ceiling-tested) and new-regime
   marginal relief.
6. Compute special-rate tax per bucket (111A, 112, 112A after ₹1.25 lakh, 50AA at slab).
7. Apply surcharge part by part with the 15% cap; apply surcharge marginal relief.
8. Add 4% cess; round final tax to ₹10.
9. Subtract taxes paid for balance due/refund.

### 9.5 Integration and invariants
- **Consume, do not duplicate:** map CapitalGainsEstimate and TaxProfile into the input.
- **Per person:** one call per user; the household view renders several results.
- **Country guard:** only family.country == "IN".
- **Placement:** "Tax estimate" and "Regime comparison" cards next to tax readiness, showing the
  config's verified_on date and "estimate only; have a CA review".
- **No new dependencies:** BigDecimal and YAML are standard library; no tax gem.

Invariants: total_tax ≥ 0; rebate ≤ min(max, normal-rate tax); rebate = 0 above the ceiling;
surcharge = 0 at ≤ ₹50,00,000; cess = 4% of (tax after rebate + surcharge); no disallowed
deduction in the new regime; deductions never exceed caps; 15% cap holds on 111A/112/112A;
unknown year raises; no Float in any result.

---

## 10. Worked examples (test cases)

All figures in rupees, rounded for readability; the app computes exactly and rounds once.
"New" = new regime, "old" = old regime; resident, below 60, no other income unless stated.

### 10.1 ₹12,00,000 salary
| Line | New regime | Old regime |
| --- | --- | --- |
| Gross salary | 12,00,000 | 12,00,000 |
| Standard deduction | 75,000 | 50,000 |
| Total income | 11,25,000 | 11,50,000 |
| Slab tax | 52,500 | 1,57,500 |
| 87A rebate | 52,500 | Nil |
| Cess 4% | Nil | 6,300 |
| **Total tax** | **Nil** | **1,63,800** |

Assertions: new bill is exactly zero; old bill ₹1,63,800; with ₹1,50,000 of 80C the old bill is
₹1,17,000 (taxable ₹10,00,000, tax ₹1,12,500, cess ₹4,500); the old regime needs **₹6,50,000** of
deductions to reach zero (taxable ₹5,00,000, rebate ₹12,500).

### 10.2 ₹25,00,000 salary
| Line | New regime | Old regime |
| --- | --- | --- |
| Gross salary | 25,00,000 | 25,00,000 |
| Standard deduction | 75,000 | 50,000 |
| Total income | 24,25,000 | 24,50,000 |
| Slab tax | 3,07,500 | 5,47,500 |
| Surcharge | Nil | Nil |
| Cess 4% | 12,300 | 21,900 |
| **Total tax** | **3,19,800** | **5,69,400** |

| Old-regime deductions | Taxable income | Old total | New total |
| --- | --- | --- | --- |
| None | 24,50,000 | 5,69,400 | 3,19,800 |
| ₹1,50,000 (80C) | 23,00,000 | 5,22,600 | 3,19,800 |
| ₹2,25,000 (80C + NPS 50k + 80D 25k) | 22,25,000 | 4,99,200 | 3,19,800 |
| ₹8,00,000 | 16,50,000 | 3,19,800 | 3,19,800 |

At ₹25 lakh gross the old regime needs about **₹8,00,000** of deductions to break even.

### 10.3 Salaried investor: ₹5,00,000 LTCG + ₹1,00,000 STCG
Gross salary ₹15,00,000; listed Indian equity, STT paid; LTCG from a lot held over 12 months,
STCG from one held under 12 months; FY 2026-27; no other income.

| Line | New regime | Old regime |
| --- | --- | --- |
| Salary income (after standard deduction) | 14,25,000 | 14,50,000 |
| Slab tax on salary | 93,750 | 2,47,500 |
| LTCG | 5,00,000 | 5,00,000 |
| Less 112A exemption | (1,25,000) | (1,25,000) |
| Taxable LTCG at 12.5% | 46,875 | 46,875 |
| STCG at 20% | 20,000 | 20,000 |
| Total income | 19,00,000 | 19,25,000 |
| 87A rebate | Nil | Nil |
| Surcharge | Nil | Nil |
| Tax before cess | 1,60,625 | 3,14,375 |
| Cess 4% | 6,425 | 12,575 |
| **Total tax** | **1,67,050** | **3,26,950** |

The new regime wins by **₹1,59,900**; the difference comes from salary slabs, not capital-gains
rates, which are identical. The old regime's total income is ₹25,000 higher only because its
standard deduction is smaller.

| Variant | New-regime result | Why |
| --- | --- | --- |
| Salary ₹12,00,000 gross, same gains | ₹1,24,150 | Total income ₹16,00,000 exceeds the ₹12 lakh ceiling, so the ₹52,500 slab tax is fully payable |
| Salary ₹6,00,000 gross, same gains | ₹69,550 | Slab tax ₹6,250 is rebated, but the rebate cannot touch ₹66,875 of special-rate tax |
| Non-resident, ₹12,00,000 salary, no gains | ₹54,600 | No 87A rebate for non-residents |

### 10.4 Extra boundary cases
| Case | Expected total tax |
| --- | --- |
| Salary ₹12,80,000, new (marginal relief) | ₹5,200 |
| Salary ₹13,00,000, new (marginal relief) | ₹26,000 |
| Salary ₹50,00,000, new (income ₹49,25,000, no surcharge) | ₹10,99,800 |
| Salary ₹50,75,000, new (income ₹50,00,000, no surcharge) | ₹11,23,200 |
| Salary ₹51,00,000, new (surcharge marginal relief) | ₹11,49,200 |
| Old regime, income ₹5,00,000 | Nil |
| Old regime, income ₹5,00,100 (rebate cliff) | ₹13,020 |
| New regime, income ₹12,00,000: normal ₹8,00,000 + taxable LTCG ₹4,00,000 | ₹52,000 |
| Senior (60) ₹12,00,000 salary, old | ₹1,61,200 |
| Super senior (80) ₹12,00,000 salary, old | ₹1,50,800 |
| New regime, income ₹1,00,00,000 | ₹29,51,520 |
| Old regime, income ₹1,00,00,000 | ₹32,17,500 |

Each row becomes a fixture recording the config version, so a future Budget change fails loudly
instead of silently changing the expected number.

---

## 11. Edge cases and tests

### 11.1 Edge cases
1. **Thresholds, exactly and one rupee above:** 4L, 8L, 12L, 12,70,588, 16L, 20L, 24L, 50L,
   1Cr, 2Cr, 5Cr.
2. **87A boundary:** 12,00,000 (zero), 12,00,001 (one rupee plus cess), 12,70,588 (relief ends),
   12,70,589 (normal slabs). Old-regime cliff: 5,00,000 is zero, 5,00,100 is about 13,020.
3. **Surcharge marginal relief** at each threshold, including large special-rate gains; rebate
   ceiling includes special gains; rebate capped at normal-rate tax.
4. **HRA:** four metros FY 2025-26 vs eight FY 2026-27 (Secondary); mid-year salary/rent changes;
   rent-minus-10% limb binding; HRA and 80GG exclusive; own-house-in-city disallowed.
5. **Deduction ceilings:** shared 80C; extra 80CCD(1B); 80D buckets; 80G 10% and 2,000 cash cap;
   80TTA/80TTB exclusivity; 80CCD(2) 14% in the new regime.
6. **Capital gains:** aggregate 1.25 lakh across brokers; STCL vs STCG/LTCG; LTCL only vs LTCG;
   eight-year carry-forward; no carry-forward on a belated return; 50AA debt funds; pre-2023
   units; property pre/post 23 July 2024; SGB year switch; foreign 24 months; buyback.
7. **Rounding:** income and tax to 10 rupees; zero stays zero.
8. **Invalid input:** negative/nil amounts, contradictory age band, unknown year or regime,
   non-INR family - raise or warn, never compute. No income returns a complete zero result with
   warnings, not an exception. Several employers: aggregate salary, one standard deduction.
9. **NRI/RNOR:** no rebate for NR; RNOR treated as resident for 87A but flagged Secondary.
10. **Very high income:** the 15% surcharge cap on 111A/112/112A must hold.

### 11.2 Tests to write
| Test file | Covers |
| --- | --- |
| tax/year_config_test.rb | Both years load; unknown year raises; BigDecimal; law label; shared slabs |
| tax/calculator_test.rb | The three worked examples and the boundary table |
| tax/marginal_relief_test.rb | 87A relief zone; surcharge relief at 50L/1Cr/2Cr/5Cr |
| tax/capital_gains_tax_test.rb | ₹1.25L aggregate; set-off; debt-fund slab; property option; foreign 24 months; SGB year switch |
| tax/deduction_caps_test.rb | Shared 80C ceiling; 1B; 80D buckets; 80G caps; 80TTA/80TTB; new-regime list |
| tax/regime_comparison_test.rb | Break-even rows; the ₹12L/₹15L dip; cliff warning |
| test/fixtures/files/tax/india_worked_examples.yml | Golden inputs/outputs tagged with the config year |
| System test on the planning page | Household with no tax data renders "not enough data" without error |

Property-style checks: never negative; non-decreasing in income outside relief zones; never falls
when a deduction is added; parts sum to the total; marginal rate between 0% and 105% outside
relief zones.

---

## 12. Sources and verification log

### 12.1 Official
| Source | Supports |
| --- | --- |
| [Finance Bill 2026, First Schedule](https://www.indiabudget.gov.in/doc/Finance_Bill.pdf) | Old-regime slabs both years; surcharge; 15% cap on 111A/112/112A; cess |
| [Finance Bill 2026 memorandum](https://www.indiabudget.gov.in/doc/memo.pdf) | No rate change; new-regime slabs both years; s.202; surcharge and relief; SGB, buyback, STT changes |
| [Budget 2026-27 speech](https://www.indiabudget.gov.in/doc/budget_speech.pdf) | Act 2025 from 1 Apr 2026; no personal rate changes; filing/revised-return changes |
| [Budget 2025-26 memorandum](https://www.indiabudget.gov.in/budget2025-26/doc/memo.pdf) | ₹60,000/₹12L rebate and relief; rebate excludes special rates; TDS thresholds |
| [Budget 2024-25 memorandum](https://www.indiabudget.gov.in/budget2024-25/doc/memo.pdf) | ₹75,000 standard deduction; family pension; 14% employer NPS; capital-gains rates/periods; 65% specified-fund definition |
| [Finance (No.2) Bill 2024](https://www.indiabudget.gov.in/budget2024-25/doc/Finance_Bill.pdf) | Text of ss.50AA, 111A, 112, 112A amendments |
| [PIB, 1 Apr 2026](https://www.pib.gov.in/PressReleasePage.aspx?PRID=2248005) | Act 2025 in force; Rules 2026 notified 20 Mar 2026; policy unchanged |
| [e-filing portal, tax slabs AY 2026-27](https://www.incometax.gov.in/iec/foportal/help/individual/return-applicable-1) | Slabs, surcharge, 87A, new/old deduction lists, 24(b) (reviewed 09-Jul-2026) |
| [e-filing Tax Payments FAQ](https://www.incometax.gov.in/iec/foportal/help/all-topics/e-filing-services/tax-payments-faq) | Advance-tax ₹10,000; new Act ss.404/405/408/424/425; TDS ss.392/393 |
| [80G FAQ PDF](https://www.incometax.gov.in/iec/foportal/sites/default/files/2025-12/FAQs_80G_Section_mentioned_(final)_to_upload.pdf) | 80G categories; 10% adjusted-GTI cap; ₹2,000 cash cap |
| [New vs Old Regime FAQs](https://www.incometax.gov.in/iec/foportal/help/new-tax-vs-old-tax-regime-faqs) | Regime mechanics; Form 10-IEA; HRA not in new regime (stale on standard deduction) |

### 12.2 Secondary
| Source | Supports |
| --- | --- |
| [CAclubindia, new regime FY 2026-27](https://www.caclubindia.com/articles/new-tax-regime-fy-202627-complete-slab-rebate-marginal-relief-reference-56353.asp) | FY 2026-27 unchanged; relief zone ends near ₹12.71 lakh |
| [TaxGuru, s.156 is the new s.87A](https://taxguru.in/income-tax/section-156-section-87a-changed-didnt.html) | 87A → 156; rebate capped at normal-rate tax; LTCG example |
| [CAclubindia, HRA AY 2026-27](https://www.caclubindia.com/articles/hra-tax-calculation-in-salary-for-ay-202627-55861.asp) | HRA three-limb formula; four metros for FY 2025-26 |
| [TaxGuru, HRA eight cities](https://taxguru.in/income-tax/hra-exemption-8-cities-qualify-50-percent-exemption-practical-guide.html) | Bengaluru, Hyderabad, Pune, Ahmedabad from FY 2026-27 |
| [Zerodha Varsity, foreign stocks](https://zerodha.com/varsity/chapter/foreign-stocks-and-taxation/) | 24 months/12.5%; Rule 115 practice; Schedule FA; FTC |
| [CAclubindia, property LTCG](https://www.caclubindia.com/articles/long-term-capital-gain-on-immovable-properties-after-budget-2024-53556.asp) | 20%-with-indexation option for pre-23-July-2024 property |
| [Economic Times, realty amendment](https://economictimes.indiatimes.com/news/economy/policy/compute-tax-either-at-12-5-without-indexation-or-20-with-indexation-on-realty-transactions-govt-moves-amendment/articleshow/112325188.cms) | Government moved the lower-of-two-computations amendment |

### 12.3 Still unverified - flag, ask or omit
1. **HRA metro list from FY 2026-27** (eight cities): multiple secondary sources agree; the Rules
   2026 notification was not machine-readable here. Verify before shipping.
2. **New-Act section mappings** beyond those confirmed (202, 156, 196-198, 70(1)(x), 392/393,
   404/405/408, 424/425). Do not quote unchecked section numbers.
3. **80CCD(1) percentage for government employees** (10% vs a higher cap).
4. **Basic-exemption adjustment against 112A LTCG** - clear for 111A/112, contested for 112A.
5. **Pre-1-April-2023 debt-fund units** - legacy grey area; ask for the purchase date.
6. **80EE/80EEA/80EEB continuation**, buyback holding-period/rate mechanics, and the surcharge
   split for mixed normal + special income above 2 crore - confirm with a CA.
7. **LTA under the 2025 Act / Rules 2026**, professional-tax caps by state, RNOR and 87A, and
   filing dates under the 2025 Act - policy stable, details to confirm.

### 12.4 Re-verify every February
1. Read the Finance Act/Bill First Schedule, memorandum and Budget speech direct-tax part;
   re-read the e-filing slab page and check its last-reviewed date.
2. Check CBDT circulars issued after the Budget.
3. Diff config/tax/india/YYYY-YY.yml against last year's file (every diff is a test change),
   run the golden fixtures (a changed number without a config diff is a bug), and move
   verified items off the unverified list.

---

*End of document. Re-verify every February and before any number ships to a household.*
