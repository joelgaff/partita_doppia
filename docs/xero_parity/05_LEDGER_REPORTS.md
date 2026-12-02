# 05 — Ledger reports

Xero's "Accounting" report group, apart from the bank reports (plan 06). Account Transactions
comes first, because every other report drills down into it. Depends on plan 01.

## What Xero has

| Report | What it shows |
|--------|---------------|
| **Account Transactions** | Every transaction in one or more chosen accounts for a period: Date, Source (Invoice, Bill, Spend Money, Manual Journal…), Description, Reference, Debit, Credit, Running balance, plus optional Contact, tracking and tax columns. Opening balance row first, closing balance last, per account. Grouping by account, optionally by contact or tracking. This is the drill-down target from every report amount. |
| **Account Summary** | One account, one row per month: opening, debits, credits, net movement, closing. |
| **General Ledger Summary** | Every account with activity: opening balance, debits, credits, net movement, closing balance, grouped by account type. (A favourite here.) |
| **General Ledger Detail** | Account Transactions for **all** accounts, grouped by account. |
| **Journal Report** | Every ledger entry (journal) in order: journal number, date, source, and each leg (account, debit, credit, tax). Filter by source type and date. |
| **Trial Balance by Date Range** | Like the trial balance, with opening balance, movement and closing for a range instead of balances as at a date. |
| **Owner's Equity Summary** | Equity accounts: opening, movements (net profit, drawings, contributions), closing. Comparison columns. |
| **General Ledger Exceptions** | Transactions unusual for their account: amounts far outside the account's normal range, odd tax rates, unusual contacts. A review aid. |

## What we have

`Reports::GeneralLedger` (one account, running balance) behind
`Reports::GeneralLedgersController`. `entry_path_for` links a ledger row to its document.
`Reports::TrialBalance` (as at a date).

## Design

- **Account Transactions** grows out of `Reports::GeneralLedger`. Keep the URL and the sidebar
  link, and widen it: `account_ids` (one or many), a period, plan 01 filters (tracking, contact),
  optional columns (contact, tracking, tax rate, source type), group by account (default) or
  contact. Opening balance = sum before `from`, closing = opening + movement. Every row links via
  `entry_path_for`. Rename the page title to "Account transactions", and keep the old route
  as an alias.
- **Source column**: add `Plutus::Entry#source_label` (from `commercial_document`: the
  documentable's model name, "Payment", "Transfer", or "Manual journal").
- **Account Summary**: `Reports::AccountSummary`, months × (opening, debit, credit, closing) for
  one account. One grouped query, `strftime('%Y-%m', date)` in SQLite.
- **General Ledger Summary**: `Reports::GeneralLedgerSummary`, per account: opening, debits,
  credits, net, closing, grouped by Plutus type then report section (plan 02). Two grouped queries
  (before `from`, and within the window). Hide accounts with no opening and no activity, unless
  the zero-rows option is on. Account names link to Account Transactions.
- **General Ledger Detail**: Account Transactions with all accounts. Paginate per account, or
  stream the CSV: it can be large.
- **Journal Report**: `Reports::JournalReport` lists `Plutus::Entry` rows in the window, each with
  its amounts, numbered by entry id. Filter by source. Sort by date, then id.
- **Trial Balance by Date Range**: a `from` on the existing trial balance. When present, show
  opening / movement / closing columns.
- **Owner's Equity Summary**: equity accounts plus a computed "Current year earnings" row (net
  profit from plan 02 for the fiscal year to date, using plan 15's fiscal year). Columns are
  opening, movement and closing.
- **General Ledger Exceptions**: `Reports::LedgerExceptions` flags, per expense/revenue account
  over the last 12 months, any line more than 3 standard deviations from the account's mean, or
  more than 5× its median, and any line whose tax rate differs from the account's most common
  one. Each flag gives a reason. Keep the rules simple and listed in the code, and don't attempt
  Xero's model.

## Tests first

1. Account Transactions: opening plus movement equals closing. Multiple accounts each get their
   own block. Contact and tracking filters. Drafts and voided excluded.
2. Account Summary: 12 months, each closing equals the next opening.
3. GL Summary: total debits equal total credits. Closing balance per account equals the balance
   sheet and P&L figures.
4. Journal Report: every entry balances. The source label is right for each document type.
5. Trial Balance by range: the closing column equals today's trial balance as at `to`.
6. Ledger Exceptions: a fixture with one outlier flags it, and steady accounts flag nothing.

## As built

- **Account transactions** is `Reports::GeneralLedger`, still at `/reports/general_ledger` (and
  `/reports/account_transactions`), with `account_id=all` for the general ledger in detail. Source,
  reference and contact are always shown rather than optional. With a tracking filter the postings
  are document and journal lines, so control accounts have none. Figures on a tracking-filtered
  report open it under the same filter.
- `Reports::GeneralLedgerSummary`, `Reports::AccountSummary`, `Reports::JournalReport`,
  `Reports::EquitySummary` and `Reports::LedgerExceptions` each have a page under Reports.
- **Trial balance**: with no start date it is balances as at the date (it now opens that way);
  with one it adds opening, debit and credit columns. Before this it showed movement over a range.
- **Exceptions** judges an account only once it has six lines in the twelve months, and flags a
  tax rate only when at least three quarters of the account's lines agree on another.
- Not built: grouping by contact, optional columns, comparison columns on the equity summary,
  paging the all-accounts ledger (`BACKLOG.md`).

## Prompt

> Build plan 05 in `docs/xero_parity/05_LEDGER_REPORTS.md` on the plan 01 framework: widen the
> general ledger into Account Transactions (many accounts, filters, opening/closing, source
> column; the drill-down target for every report amount), then Account Summary, General Ledger
> Summary, General Ledger Detail, Journal Report, Trial Balance by date range, Owner's Equity
> Summary and a simple General Ledger Exceptions report. Tests first, one report at a time.
