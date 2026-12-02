# 09 — Sales and purchases reports

Xero's Sales and Purchases report groups, plus customer statements. Depends on plan 01.
Credit notes and overpayments appear in Xero's versions; we add them to these reports when
those document types exist (`BACKLOG.md`).

## What Xero has

**Sales**
- **Accounts Receivable Aging Summary** (we have it): per contact, Current, < 1 month, 1, 2, 3,
  Older, Total. Ageing by due date or invoice date, and periods of a month or a number of days.
- **Accounts Receivable Aging Detail**: the same buckets, with every outstanding invoice listed
  under its contact (number, date, due date, reference, amount, paid, due).
- **Receivable Invoice Summary**: a list of invoices in a period: number, contact, date, due,
  reference, status, total, paid, due. Filter by status and contact. Optional prepayment and
  overpayment rows.
- **Receivable Invoice Detail**: the same, line by line (item, description, quantity, unit price,
  account, tax, tracking, amount).
- **Customer Invoice Activity**: per customer over a period: opening balance, invoices, payments,
  credits, closing balance, each transaction listed.
- **Billable Expenses – Outstanding**: billable costs not yet put on an invoice, by customer.

**Purchases**: the mirror images: AP Aging Summary (we have it), AP Aging Detail, Payable
Invoice Summary, Payable Invoice Detail, Supplier Bill Activity. (Expense Claim Detail isn't used.)

**Business overview**
- **Contact Transactions – Summary**: for one contact, every receivable, payable and cash
  transaction in a period, with totals.
- **Income and Expenses by Contact**: per contact, income and expenses in a period, and the net.

**Customer statements** (Sales → Invoices → Statements in Xero): activity or outstanding-only
statement per customer, PDF and email.

## What we have

`Reports::AccountsReceivableAging`, `Reports::AccountsPayableAging` (a summary only; AP uses
bill date + 30 days). Invoice and bill indexes with filters. `Document#unbilled` scope and
`Contacts::BillableExpensesController`. `InvoicePdf`, and invoice email (`InvoiceMailer.send_invoice`).

## Design

- **Aging, detail and options**: extend both aging reports with `detail: true` (invoices listed
  under each contact; one object, two views), `age_by: :due_date | :date`, and `period: :month |
  days(n)`. The bucket logic moves into a shared `Reports::Aging` concern used by both. Once
  bills have `due_date` (plan 07), AP ages by it.
- **Invoice / bill summary and detail**: `Reports::DocumentRegister` with `kind: :invoice | :bill`,
  `detail:`, a period, status (draft, approved/awaiting payment, paid, voided), and contact. The
  summary rows are documents, and the detail rows are lines (with item from plan 08, and
  tracking). These are tabular. The CSV export is the main use, so make sure it's clean.
- **Customer Invoice Activity / Supplier Bill Activity**: `Reports::ContactActivity`
  (`side: :receivable | :payable`): opening balance = outstanding at `from`; invoices, payments
  (and later credits) in date order, with a running balance; closing.
  One block per contact, or one contact.
- **Contact Transactions Summary**: for one contact, the union of their invoices, bills,
  expenses, deposits and payments in the period, with totals by type. A link to it goes on the
  contact page.
- **Income and Expenses by Contact**: `Reports::IncomeExpenseByContact`, a P&L amount per contact
  from `LineSource` (plan 01), split into revenue accounts and expense accounts. Expenses and
  deposits use their contact. Basis-aware (plan 03).
- **Billable Expenses – Outstanding**: from `Document.unbilled` with `billable_to` set, grouped
  by customer: date, vendor, description, amount, each linking to the cost, plus an "Add to
  invoice" link that opens a new invoice for that customer (the billable frame is already there).
- **Customer statements**: `StatementsController` (customer, period, type: activity |
  outstanding). It renders `Reports::ContactActivity` as a paper page sharing the `invoices/_paper`
  styles, with a PDF and an email action (a `StatementMailer` modelled on `InvoiceMailer.send_invoice`, with the PDF attached). No
  share link.

## Tests first

1. Aging detail: bucket totals equal the summary's. Age by date vs by due date moves an invoice
   between buckets. Day-based periods.
2. Document register: status filters (a part-paid invoice is "awaiting payment"). Detail line
   totals equal the summary document totals.
3. Contact activity: opening + invoices − payments = closing, and the closing equals the AR
   aging total for that contact at `to`.
4. Income and expenses by contact: totals equal the P&L for the same window.
5. Billable outstanding: billed costs (draft invoice included, per `Document#billed_on`) are
   absent.
6. Statement email: a mailer test with the PDF attached, addressed to the contact's email.

## As built

- `Reports::Aging` (shared by both aging reports: `detail`, `age_by`, bucket `days`, balances as at
  the date), `Reports::DocumentRegister` (invoice and bill registers, summary or line detail),
  `Reports::ContactActivity` (customer and supplier), `Reports::ContactTransactions`,
  `Reports::IncomeExpenseByContact` and `Reports::BillableExpensesOutstanding`, each under Reports.
- Statements: `Statement` (activity or outstanding), `StatementPdf`, `StatementMailer`, and
  `Reports::StatementsController` at `/reports/statement`, reached from Customer activity.
- Buckets are a number of days wide (7, 14, 30, 60); there are no calendar-month buckets.
- The registers list drafts and voided documents under their status and leave them out of totals.
- Aging used to show today's balance whatever date was asked for; it is now as at the date.
- Not built: credit notes, prepayments and overpayments (no such documents yet), and the item
  column on the register detail (items are plan 08).

## Prompt

> Build plan 09 in `docs/xero_parity/09_SALES_AND_PURCHASES_REPORTS.md` on the plan 01 framework:
> aging detail and options for AR and AP, invoice/bill registers (summary and line detail),
> customer and supplier activity, contact transactions summary, income and expenses by contact,
> billable expenses outstanding, then customer statements (PDF and email). Tests first.
