# 06 — Bank reports

Xero's bank reports, including the reconciliation report that is already in `BACKLOG.md`
(this plan replaces that line). Depends on plan 01.

## What Xero has

- **Bank Summary**: per bank account (and credit card): opening balance, cash received, cash
  spent, closing balance for a period. A total row.
- **Bank Reconciliation** (a report pack; "Contents: 1. Bank Reconciliation Summary", with
  more sections addable). Inputs: a bank account (required), a date, and the **bank statement
  ending balance** (optional; otherwise the statement's balance from the feed). Sections:
  1. **Summary**: balance per statement (imported lines), plus outstanding payments, less
     outstanding receipts, = balance in Xero (ledger). A difference line if they don't agree.
  2. **Outstanding payments / receipts**: ledger transactions in the account with no matched
     statement line, as at the date.
  3. **Unreconciled statement lines**: imported lines not yet matched or created.
  4. **Reconciled statement lines** in the period, with what each was matched to.
  5. Possible problems: lines deleted after reconciliation, and duplicates.
- **Bank Reconciliation Detail**: the same thing, every line listed.
- **Duplicate Statement Lines**: statement lines with the same date, amount and payee in one account.
- **Uncoded Statement Lines**: the unreconciled lines as a shareable list, with a comment per
  line so a client (or you on your phone) can say what each one was.

## What we have

The reconcile page (`BankTransactionsController#index`) and `Reconciliation::Summary`, which
compares the ledger to the statement balance in a strip at the top. `BankTransaction` carries its
match (`Payment#bank_transaction_id`, a line's `document`). `BankAccountActivity` service.
Imports dedupe on `external_id` and on a composite index. `ignore` exists on statement lines.

## Design

- **Bank Summary**: `Reports::BankSummary`, one row per `BankAccount` (active, plus archived
  ones with activity), using the ledger account: opening (before `from`), received (debits),
  spent (credits), closing. Credit cards show in their natural sign. Each account name links to
  Account Transactions (plan 05).
- **Bank Reconciliation**: `Reports::BankReconciliation`, taking `bank_account`, `as_of`, and an
  optional `statement_balance`:
  - `statement_balance` = the input, else the running statement balance from imported lines up to
    `as_of` (the feed's `balance` where SimpleFIN provides one; reuse `Reconciliation::Summary`'s
    logic instead of duplicating it).
  - `outstanding`: ledger amounts on the bank's ledger account dated ≤ `as_of` with no statement
    line matched to them (payments without `bank_transaction_id`, expenses/deposits/transfers not
    linked to a line), split into payments and receipts.
  - `unreconciled`: `BankTransaction`s dated ≤ `as_of`, not matched and not ignored.
  - `reconciled`: matched in the period.
  - Equation shown as Xero does: statement balance − outstanding payments + outstanding receipts
    = ledger balance, and a **Difference** row in red when it isn't zero.
  - Sections are collapsible (a `details` element, no JS needed). CSV and PDF via plan 01.
- **Detail**: the same object, with each section fully listed instead of totalled.
- **Duplicates**: `Reports::DuplicateStatementLines` groups lines in one account by
  (date, amount, normalised payee via `Reconciliation::PayeeKey`) having count > 1, excluding
  lines whose `external_id`s differ **and** that both match documents (they are real repeats).
  Each group links to the reconcile page filtered to those lines. This also checks the import
  dedupe.
- **Uncoded lines, shareable**: reuse the share-link pattern (`Shareable`, as for invoices):
  `BankAccountShare` with a token, `/u/:token` public page (layout `public`: no scripts, nothing
  from another site) listing unreconciled lines with a one-line comment field per line. A
  comment saves as a `BankTransaction#note` and shows on the reconcile page. Expiry and sweeping
  as for invoice shares. This is the lowest priority section. Build it only if it's wanted.

## Tests first

1. Bank Summary: opening + received − spent = closing. A transfer counts in both accounts.
2. Bank Reconciliation: a fixture with one unmatched payment, one unmatched statement line and
   one matched pair gives the right equation. Difference is zero when consistent, and non-zero
   when a ledger amount is missing.
3. Statement balance input overrides the computed one.
4. Duplicates: two identical id-less lines are found. Two identical lines with different external
   ids that both match documents are not.
5. If the share is built: token lookup, expiry, the same 404 for every bad link, comment saves,
   no script tags in the public layout.

## As built

- `Reports::BankSummary`, `Reports::BankReconciliation` (summary, and `detail` for every line) and
  `Reports::DuplicateStatementLines`, each under Reports; the reconcile page links to the
  reconciliation report.
- The equation is the one Xero prints: books + outstanding payments − outstanding receipts +
  statement lines not yet reconciled = the statement balance to expect, then the difference from
  the statement balance. The statement balance is the one typed in, else the bank's own from the
  feed rolled back to the date, else the imported lines added up
  (`Reconciliation::Summary.statement_balance`); the page says which, and warns when it is only
  the lines added up.
- Postings to the bank's ledger account dated before its first statement line are taken as
  cleared, so imported history doesn't flood the outstanding lists.
- Every figure is in the statement's sign: a card owing is negative.
- The detail lists rather than folds: the shared report table has no collapsible sections.
- Not built: the shareable uncoded-lines page (left for a separate ask, as the prompt says).

## Prompt

> Build plan 06 in `docs/xero_parity/06_BANK_REPORTS.md`: Bank Summary, a Bank Reconciliation
> report (summary and detail: statement balance vs ledger with outstanding and unreconciled
> lines, reusing `Reconciliation::Summary`), and a Duplicate Statement Lines report. Tests
> first. Leave the shareable uncoded-lines page for a separate ask. Remove the reconciliation
> report line from `BACKLOG.md` when done.
