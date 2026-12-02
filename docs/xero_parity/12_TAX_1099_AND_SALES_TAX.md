# 12 — Tax: 1099 and sales tax

Xero's US tax reports. Neither of Xero's own tax modules was set up in this organisation (the 1099
page shows its "get started" screen, and automatic sales tax is off), but the Sales Tax Report is a
favourite, and contractors are paid (there is a contract-labour contact group). Depends on plans
01 and 13.

## What Xero has

**1099** (Tax → 1099): set up in three steps:
1. **Manage W-9s**: mark contacts that need a 1099, collect W-9 details (legal name, TIN,
   business type, address), and track W-9 status.
2. **Prepare 1099s**: **rules** pick which payments count: "payments to these contacts, from
   these accounts, are box X on form NEC/MISC". Totals per payee per box, the $600 threshold,
   exclusions (credit card payments are excluded, because the card processor reports them on a 1099-K).
3. **E-file** through a partner. Export the list too.

**Sales Tax Report** (old style, being phased out): Sales Tax Summary for a period: per tax rate
(and optionally per tax component), the taxable sales, non-taxable sales, tax collected, and
optionally the accrual basis. Tabs: Summary and **Sales Tax Audit Report** (every transaction
behind each figure). Buttons: Save as draft, Publish, Print, Export.

**Tax Reconciliation**: tax recorded on transactions vs tax filed (the published reports), and the
difference.

## What we have

`TaxRate` (hand-entered, settings), tax on `LineItem`, an importer for Xero's tax rates CSV.
`Contact#tax_number`. No 1099 support.

## Design

### 1099

- `Contact` gets `needs_1099` (boolean), `legal_name`, `business_type` (individual, sole
  proprietor, LLC, partnership, S corp, C corp), and `w9_received_on`. **TIN**: store it
  encrypted (Active Record encryption, non-deterministic). Show it masked except the last four
  digits, and never log it (add it to `filter_parameters`). Reuse `tax_number` only if it holds
  the TIN today. Check before migrating.
- `Form1099Rule` (organisation, `form` NEC/MISC, `box` e.g. "NEC-1", "MISC-1 Rents",
  `account_ids`, `contact_group_id` optional (plan 13) or "all 1099 contacts").
- `Reports::Form1099` takes `tax_year`. For each contact with `needs_1099`, it sums the
  **cash paid** in the calendar year (payments on bills, expenses: by payment date, using plan
  03's allocation to find the account) on accounts named by a rule, per box. It excludes payments
  from bank accounts that are credit cards (the 1099-K rule) and shows each excluded amount
  separately. It flags payees at or over the threshold (a constant per form, `600` for NEC/MISC,
  and keep it a setting, because thresholds change: check the IRS figure for the year when
  building), missing W-9, missing TIN, and missing address.
- Output: an on-screen table (payee, legal name, TIN last four, box, amount, flags) and a CSV in
  the column layout an e-file service accepts (pick the service when building, e.g. Track1099
  or IRS IRIS, and match its import template). No e-filing from the app.
- A history test fixture: a year of payments across three contractors, one under the threshold
  and one paid by card.

### Sales tax

- `Reports::SalesTax` for a period: per `TaxRate`, taxable sales (net amount of lines carrying a
  rate with a non-zero percentage), non-taxable sales (lines with no rate or a 0% rate), and tax
  collected (the line tax). Invoices and deposits only: purchases are not part of US sales tax.
  Basis option (plan 03).
- An audit tab: every line behind each figure, linking to its document.
- **Filing record**: `SalesTaxReturn` (organisation, period from/to, `filed_on`, the summary
  totals frozen as JSON, notes). "Mark as filed" saves one.
- **Tax Reconciliation**: per period, tax now recorded vs tax on the filed return, and the
  difference. It catches documents edited after filing (plan 15's lock date prevents most of these).

## Tests first

1. 1099: the threshold, the credit-card exclusion, the rule picking accounts, cash timing (a bill
   dated in December but paid in January counts in the next year).
2. TIN is encrypted at rest and masked in views. It's absent from logs (a request test asserts the
   parameter is filtered).
3. CSV matches the chosen service's template header exactly.
4. Sales tax: taxable vs non-taxable split, tax collected equals the sum of line tax, drafts
   excluded, deposits included.
5. Tax reconciliation: editing a filed-period invoice shows a difference.

## Prompt

> Build plan 12 in `docs/xero_parity/12_TAX_1099_AND_SALES_TAX.md`: 1099 fields on contacts
> (TIN encrypted and masked), 1099 rules, a Form 1099 report on cash paid per payee per box
> with the threshold, credit-card exclusion and missing-detail flags, and a CSV for the
> e-file service I name. Then a Sales Tax report with an audit view, filed returns and a tax
> reconciliation. Tests first. Ask me which e-file service before writing the CSV.
