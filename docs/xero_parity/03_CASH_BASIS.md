# 03 — Cash basis

The Accrual / Cash switch on P&L-type reports. This organisation's two favourite reports are
cash-basis income statements, so this matters more than its place in the list suggests.
Depends on plan 01. Plan 02 is where it shows first.

## What Xero does

On cash basis, a report counts income and expense **when money moves**, not when an invoice
or bill is dated:

- **Invoices and bills**: each payment recognises a share of the document's lines on the
  payment date. Share = payment amount ÷ document total, applied to every line (and its tax)
  on the line's own account and tracking. A half-paid invoice shows half its income.
- **Spend money / receive money** (our `Expense` and `Deposit`) are cash already: same as accrual.
- **Transfers** move cash between bank accounts. They are not income or expense on either basis.
- **Manual journals** appear on cash-basis reports only when the journal is marked "Show on cash
  basis reports" (a per-journal flag in Xero, on by default for new journals).
- **Credit notes and overpayments** follow the same allocation rule when they are applied.
  We don't have these yet (`BACKLOG.md`). When they arrive they must implement the allocation
  interface below.
- On a cash-basis balance sheet, Accounts Receivable and Accounts Payable are zero, and the
  difference lands in current-year earnings. (Xero's balance sheet offers cash basis too.)

## What we have

Every posting is accrual. A `Document` posts `ledger_legs` on its date, and `Payment` posts
settlement legs (bank ↔ AR/AP) on `paid_on`. `Payment` belongs to `document`, with `amount`
and `paid_on`.

## Design

**Computed, not posted.** Don't post a second ledger. Cash basis is a view over the same data:
`Reports::CashBasisSource` yields the same (account, date, amount, tracking, contact) tuples as
`Reports::LineSource` (plan 01), from these rules:

1. For each posted **Invoice/Bill** (anything `settleable`), for each `Payment` in the window:
   `fraction = payment.amount / document.total`. For each line, emit `line.net × fraction` on
   the line's account and `line.tax × fraction` on the tax account, dated `paid_on`. Rounding:
   allocate to the cent, and put the remainder on the last line, so a fully paid document
   adds up exactly to its accrual figures.
2. **Expense, Deposit** and other non-settleable documents: emit lines exactly as `LineSource`
   does.
3. **JournalEntry**: emit only when `cash_basis` is true (a new boolean, default true, a checkbox
   on the journal form). `Imports::XeroJournalsService` and the API import set it from Xero's
   `ShowOnCashBasisReports` where the source carries it. Check what the Journal report CSV and
   the ManualJournals API actually provide before writing the importer change, and test it with
   a fixture.
4. Documents imported from Xero's Journal report as plain journal entries (Xero's
   ACCREC/ACCPAY were skipped, so this should be rare): treat as rule 3, and list any found in
   `documents:audit` output so they can be fixed.

A report object takes `basis:`. When it's `:cash`, it reads from `CashBasisSource` instead of
the ledger for revenue and expense accounts. The balance sheet on cash basis excludes the
AR/AP control accounts (from `OrganizationSettings`) and adds the difference to current earnings.

**Performance:** the source is per-window. Load the payments in the window, plus their
documents and lines, in three queries (`includes`). SQLite is fine at this organisation's size.
If a 12-column monthly report gets slow, compute once for the whole range and bucket by month,
not once per column.

**Header:** the report header says "Cash Basis" or "Accrual Basis" (Xero prints it under the date).

## Tests first

1. A $1,000 invoice dated in January, paid $400 in February and $600 in March: cash P&L shows 0
   in January, 400 in February, 600 in March. Accrual shows 1,000 in January.
2. A two-line invoice (two accounts, two tracking options), paid half: each line half, tracking
   kept.
3. Rounding: three lines of $33.33/$33.33/$33.34, paid $50: the lines sum to exactly $50.00 net of tax.
4. Bill paid in full: cash expense on the payment date equals the accrual expense.
5. Expense and Deposit: cash equals accrual.
6. Journal with `cash_basis: false` is absent from cash, present on accrual.
7. Drafts, voided documents and deleted payments contribute nothing.
8. Cash-basis balance sheet: AR and AP are zero, and assets still equal liabilities plus equity.
9. Importer: a Xero manual journal not shown on cash basis imports with `cash_basis: false`.

## Acceptance against Xero

The golden cash-basis monthly income statement (ops repo) matches month by month for the closed
year. Most differences will come from imported history (journals, conversion balances). List
them and decide each one.

## As built

- `Reports::CashBasisSource`, the `basis` switch on the profit and loss, the profit and loss by tracking
  and the balance sheet, `JournalEntry#cash_basis` on the form and the importers, and the
  `documents:audit` listing. `CLAUDE.md` has the working notes.
- Shares are cumulative as well as rounded: after each payment a line has had its amount times the
  fraction paid so far, so several part payments can't drift from the accrual figures.
- Xero's ManualJournals API carries `ShowOnCashBasisReports`; the Journal report file has no such
  column, so a journal from the file shows on cash basis until someone unticks it.
- The balance sheet doesn't only drop the control accounts: it reads the ledger as if invoices and
  bills posted when paid, so tax accounts hold the tax in what was paid. Whatever else sits on a
  control account (a journal, an opening balance) comes off earnings in the year it was posted.
- Not done: the month-by-month check against Xero (`BACKLOG.md`).

## Prompt

> Build plan 03 in `docs/xero_parity/03_CASH_BASIS.md`: a computed cash-basis source
> (payments recognise a pro-rata share of their document's lines on the payment date; expenses
> and deposits are already cash; journals carry a `cash_basis` flag), a `basis:` option on the P&L,
> the P&L by tracking and the balance sheet, and the flag on the journal form and the Xero
> importers. Tests first, starting with the partial-payment and rounding cases.
