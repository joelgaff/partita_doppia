# 07 — Cash flow reports

Cash Summary (a favourite here), Business Cash Flow Summary and the short-term cash flow
projection. Depends on plans 01 and 03 (the cash-basis source does most of the work).

## What Xero has

**Cash Summary**: how cash moved, by the account each movement was coded to:

```
Income
  4700 - Timing Services                …
  Total Income
Less Expenses
  5200 - Wellness                        …
  Total Expenses
Surplus (Deficit)                       = Income − Expenses
Plus Other Cash Activity
  2009 - <credit card>                   …   (balance sheet accounts: cards, loans, owner funds, tax)
  Total Other Cash Activity
Net Cash Flows                          = Surplus + Other
Summary
  Opening Balance                       (all bank accounts)
  Plus Net Cash Flows
  Cash Balance                          = closing bank balance
  Net change in cash for period
```

Columns: the period, plus "Compare with" (previous periods, or **Average**: "Monthly average
(YTD)") and a **Variance %** column with up/down arrows. A common format, "Working capital with
income & expenses", and a related report, Bank Summary.

**Business Cash Flow Summary**: a statement of cash flows for a timeframe. Operating activities
(receipts from customers, payments to suppliers and employees, other operating cash), investing
activities (fixed asset purchases and sales), financing activities (loans, owner contributions
and drawings), net cash flow, opening and closing cash.

**Short-term cash flow projection** (Reporting → Short-term cash flow): chosen bank accounts'
balance today, plus invoices due (owed to you), minus bills due (to pay), projected over 7 /
30 / 60 days. Shows a line chart of the projected balance, three tiles (owed to you, to pay,
projected end balance) and a week-by-week breakdown table of the invoices and bills behind it.
Xero is replacing it with a paid "Cash flow manager".

## What we have

The dashboard (`DashboardController`) and `BankAccountActivity`. AR/AP aging gives what's
outstanding. Bills have no due date (`BACKLOG.md`). Today AP aging assumes 30 days.

## Design

### Cash Summary

`Reports::CashSummary` takes every movement on bank ledger accounts in the window and classifies
it by its **counter-account**:

- An Invoice/Bill payment: use the plan 03 cash-basis allocation, so the movement lands on the
  invoice's income lines and the bill's expense lines, pro-rata. (Xero does the same.)
- Expense / Deposit: their own lines.
- Transfer between two bank accounts: nets to zero across all bank accounts, so leave it out.
  Transfer to a non-bank account (e.g. paying a credit card set up as a liability without a
  bank account): Other Cash Activity on that account.
- Journal touching a bank account: the other legs of the entry, in proportion.
- Revenue/expense accounts go to Income / Less Expenses. Everything else goes to Other Cash Activity.

Check: Opening + Net Cash Flows = Closing, where opening and closing are the sum of bank
ledger balances. The report shows it, and a test asserts it.

**Average** comparison: plan 01 gains `compare: :average`, the monthly average of the
fiscal-year-to-date columns. Variance % = (period − comparison) ÷ |comparison|, with an arrow.

### Business Cash Flow Summary

`Reports::CashFlowStatement` (direct method), with the same classification as Cash Summary,
rolled up:

- Operating = Income + Expenses + Other Cash Activity on current assets and liabilities (tax,
  receivables, payables, credit cards).
- Investing = fixed-asset accounts (the Xero types `FIXED`, `NON-CURRENT`).
- Financing = equity accounts and long-term liability (`TERMLIAB`) accounts.

The mapping lives in one constant beside plan 02's `AccountSections`, keyed on `xero_type`.
A hand-made account falls back on its Plutus type, which makes it operating.

### Short-term cash flow

- Needs bill due dates. **First do the backlog item**: `bills.due_date` (default bill date + 30
  days, editable on the form, imported from Xero's `DueDate`), and switch AP aging to it.
- `Reports::CashProjection` takes `bank_account_ids`, `days` (7/30/60), and `today`. Its starting
  balance is the sum of the chosen bank accounts. Outstanding approved invoices and bills land
  on their due date (overdue ones on today). Recurring invoices add their next runs inside the
  horizon. It yields a daily series plus weekly buckets.
- The view has three tiles, a small inline-SVG line chart (no chart library: see the `dataviz`
  guidance), and a weekly table with the documents listed and linked.
- It lives under Reports, and a compact version goes on the dashboard (plan 10).

## Tests first

1. Cash Summary: an invoice paid this month shows on its income account. A bank-to-bank transfer
   is absent. A credit-card payment from the bank shows under Other Cash Activity.
   Opening + net = closing.
2. Average comparison over three months of fixtures.
3. Cash flow statement: an owner contribution goes to financing, an asset purchase to investing.
   The three sections sum to the Cash Summary's net cash flows.
4. Bill due date: a migration backfills date + 30. The importer reads `DueDate`. AP aging uses it.
5. Projection: an overdue invoice lands today, a bill in 10 days falls in week 2. A recurring
   invoice with its next run in the window is included. Drafts are excluded.

## As built

- `Reports::CashSummary`, `Reports::CashFlowStatement` (a subclass: the same movements rolled up)
  and `Reports::CashProjection`, each under Reports. Bills carry `due_date`.
- Cash is checking and savings accounts. A card is a debt: a charge on it is no cash flow, paying
  it off is Other cash activity on the card's account.
- A payment is spread over the lines it paid with plan 03's allocation; every other entry that
  touches cash goes on its own non-cash legs, exactly, so opening plus net is always closing.
- The average is a tick on the toolbar ("Monthly average (year to date)") adding an average and a
  variance % column, not a "Compare with" choice. No arrows.
- The projection is a page of its own (no CSV, PDF or saving). The dashboard's compact version
  waits for plan 10.

## Prompt

> Build plan 07 in `docs/xero_parity/07_CASH_FLOW_REPORTS.md`: the Cash Summary report
> (movements on bank accounts classified by counter-account, using the plan 03 cash allocation
> for payments, with an Average comparison), a Business Cash Flow Summary (operating / investing /
> financing), then add `due_date` to bills (the backlog item) and a short-term cash projection
> with an inline SVG chart. Tests first.
