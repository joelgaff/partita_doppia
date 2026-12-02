# 15 — Books control

Financial year, lock dates, an organisation-wide history, and Xero's Assurance dashboard. The
financial year is needed by plans 01, 02, 04 and 10. Build that part early (it's tiny), and the
rest when convenient.

## What Xero has

- **Financial settings**: financial year end (day and month), sales tax basis and period, and
  **lock dates**: "stop all users making changes on and before" (a hard lock), and an advisor-only
  lock. Nothing dated on or before the lock date can be created, edited, voided or deleted.
- **History and notes** (Accounting → History and notes, "activity summary"): every change across
  the organisation (who, when, what document, what changed), filterable by user, type and date.
  Exportable.
- **Assurance dashboard**, with four tabs:
  - *User activity*: a heatmap per user of the days they made changes, over the year.
  - *Bank accounts*: changes to bank account details (a fraud check).
  - *Contacts*: changes to contact bank details.
  - *Invoices & bills*: documents edited after being paid or reconciled, or deleted.

## What we have

`DocumentEvent` (per-document history lines: approved, reclassified, billable_changed, share
started/stopped, and so on), notes on documents (`DocumentNotesController`). Accounts have
`archived_at` with no history line (`BACKLOG.md`). No financial year, no lock date.

## Design

### Financial year

**Built with plan 01:** `OrganizationSettings#financial_year_end_month` (1–12, default 12), set
under Settings → Books, with `#financial_year_start(date)`; report presets and the balance sheet's
earnings split follow it. Still to do here: `#financial_year_end_day` (the year ends on the month's
last day today).

### Lock date

- `OrganizationSettings#lock_date` (nullable). Set under Settings → Books, with a warning.
- `LockDate` concern on `Document`, `Payment`, `JournalEntry` and `Transfer`: refuse
  create/update/destroy/void/approve/unapprove when the record's date (or, for an update, its
  old **or** new date) is on or before the lock date. The error message names the lock date.
- Importers (`Current.importing`) are let through, as for archived accounts. Bank statement
  lines are not locked, but matching and unmatching a line to a locked document is refused.
- Recoding (`Recoding`) skips locked documents and lists them as skipped.
- The UI: locked documents show a lock badge and no edit buttons.

### Organisation history

- Generalise `DocumentEvent` into an organisation-wide `Event` log, or add `AuditEvent`
  (organisation, user, subject polymorphic, action, changes JSON, created_at). Record events
  for: documents (existing events, plus created/edited/deleted with changed fields), payments,
  accounts (archive/restore, which closes that backlog item), bank accounts (details changed),
  contacts (created, edited, email/address changed), settings (lock date, invoice prefix),
  people (user added/removed).
- An `Auditable` concern with `after_commit` and `saved_changes`, which skips noisy columns.
  Never store secrets (bank feed URLs, tokens, TINs: record "changed", not the value).
- `HistoryController#index` (Accounting → History): a filterable list, CSV export,
  paginated (`Paginatable`).

### Assurance dashboard

`AssuranceController#show` with four tabs (Turbo frames), from `AuditEvent`:
- User activity heatmap: a 53×7 grid per user of event counts per day, in inline SVG or CSS grid.
- Bank account changes, contact detail changes, and documents edited after payment or
  reconciliation (an event on a document that has a `Payment` or a matched `BankTransaction`
  at the time).

## Tests first

1. The fiscal year with a June year end: `fiscal_year_for(2026-07-01)` = July 2026 to June 2027.
2. The lock date refuses creating, editing, voiding and deleting a locked document, and moving a
   document into or out of the locked range. The importer is let through. Recoding skips.
3. Matching a bank line to a locked document is refused.
4. `Auditable`: records the changed fields, records "changed" for secret fields, and records the user.
5. The assurance tab lists a paid invoice that was later edited.

## As built

- **Lock date**: `OrganizationSettings#lock_date` (Settings → Books) and the `LockDate` concern on
  `Document` and `Payment` (journals and transfers are documents; their dates are the document's).
  A document's lines follow it (`LockedLine`). Voiding, approving, unapproving and deleting are
  refused; imports are let through; `Recoding` counts what it left alone; reconcile refuses to
  match or unmatch a locked document. A payment goes by its own date, so a locked invoice can
  still be paid today. One lock date: there is no separate advisor lock.
- **History**: `AuditEvent` written by the `Auditable` concern on documents, payments, contacts,
  bank accounts, ledger accounts (which records archiving), settings and people; `/history` lists,
  filters and exports it. `DocumentEvent` stays as each document's own history. Imports write no
  audit lines. The log starts when this ships: nothing earlier is in it.
- **Assurance**: `/assurance` with four tabs: a heatmap of each person's active days, bank account
  changes, contact detail changes, and documents edited or voided after being paid or reconciled
  (the event keeps `settled` as it was at the time), or deleted.
- Not built: the financial year end **day**, and bank feed or Xero connection changes in the log.

## Prompt

> Build plan 15 in `docs/xero_parity/15_BOOKS_CONTROL.md`: the financial year end in Settings →
> Books, a lock date enforced on documents, payments, journals and transfers (importers let
> through, recoding skips), an organisation-wide audit log with a History page, and an
> Assurance dashboard. Tests first. Do the financial year first and ship it on its own.
