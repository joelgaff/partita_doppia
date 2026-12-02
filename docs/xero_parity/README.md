# Xero parity plans

Plans for the Xero reports and features Partita Doppia doesn't have yet, written from a
survey of a live Xero organisation (US edition, December 2026) shortly before Xero access ends.
Each plan holds what the Xero screen showed, so the work can be done without Xero open.

The status column in the table below says which plans are built. Each plan ends with a **Prompt**
section to paste into Claude Code when it's time to build it, and the built ones with an **As built**
section saying what was done and what was left out.

## Working agreement (how Joel wants these built)

- **One plan at a time**, in the order of the table, skipping the ones marked *set aside*.
- **Red, green, refactor.** For every behaviour: write the test, run it and watch it fail for the
  right reason, write the least code that passes, then tidy up with the tests green.
- **Small commits** along the way: one per behaviour or per refactor, not one per plan. Work
  on a branch per plan (`xero-parity-01-report-framework`, …), never on `master`: pushing
  master deploys to production.
- **Pause when a plan is complete.** Record a short screen video or GIF of the feature working
  in the running app (`bin/dev`, http://accounting.lvh.me:3001), say where the file is, and wait
  for Joel's go-ahead before starting the next plan. Use Claude in Chrome's GIF recorder in a
  browser **on the machine running `bin/dev`** (lvh.me resolves to that machine's localhost).
- Run the local CI steps in `CLAUDE.md` before calling a plan done: `bin/rubocop` (safe `-a`
  only), `bin/rails db:test:prepare test`, `bin/brakeman --no-pager`, `bundler-audit`,
  `bin/importmap audit`. Lint fixes, test-config fixes and dependency bumps each get their own
  commit, separate from feature commits.
- The first commit on the first branch adds these plan files themselves (they were written
  but not committed).

Rules from elsewhere that apply here (from `CLAUDE.md`, `CONTRIBUTING.md` and memory):

- **Ruby from mise.** Start every shell with `export PATH="$(dirname "$(mise which ruby)"):$PATH"`
  (from the repo). Otherwise `bin/rails`, `bin/ci` and the pre-push hook fail on the system Ruby.
- **Commit messages** follow the repo's style: one plain sentence saying what the app now does or
  why (e.g. "The P&L splits income, cost of sales and operating expenses, with gross profit"),
  with no `feat:` prefixes, and one concern per commit.
- **Fixtures use made-up names.** This repo is public: no organisation names, figures or Xero
  exports. Golden exports stay in `partita_doppia-ops` and are compared by hand.
- **Pushing and PRs.** Commit locally as you go. At each plan's pause, ask before pushing the
  branch and opening a PR. Earlier work merged through PRs; never merge one yourself, and never
  push `master`. The pre-push hook runs `bin/ci`. A red run blocks the push, so fix it rather
  than use `--no-verify`.
- **Hotwire first** (`CLAUDE.md` conventions): Turbo frames for report bodies, `dom_id` for
  frame ids and stream targets, Stimulus for client state. Every new page gets a `page_title`
  for the iOS app. Reads go through `Current.organization`. Money comes from `Document.posted`.
- **Security review.** Before the pause on a plan that adds a public or token page, encrypted
  fields or anything touching auth (plan 06's shareable uncoded lines, plan 15's audit log), run
  the `security-reviewer` agent and fix what it finds.
- **Keep the notes current.** When a plan is done, update `CLAUDE.md` (what now exists, briefly),
  `BACKLOG.md` (remove what's done, add what was deferred) and this table's status column.
- Use British spellings in prose, like the rest of the notes ("organisation"). Code identifiers
  keep the existing names (`Current.organization`).

## How to use these plans

- Build in the order below. The report framework (01) comes first, because most reports
  reuse its columns, basis, filters and export.
- Every plan follows the global rule: **tests first**. Write the failing test, run it, see it
  fail for the right reason, then write the code.
- Follow the conventions in `CLAUDE.md`: Hotwire first (Turbo frames for one-region updates,
  Stimulus for client state, `dom_id` for frame ids), reads through `Current.organization`,
  `Document.posted` for anything that counts money, delegated types for "same role, different
  attributes".
- When a plan finishes, update `CLAUDE.md` (what exists) and `BACKLOG.md` (what's left), and
  tick it off in the table below.

## Before Xero access ends (do this in December)

Some data exists only in Xero, and the figures are the only way to check our numbers against
Xero's. Save these to the private ops repo (`partita_doppia-ops`), **never to this public repo**:

1. **Golden report exports.** For one closed year (the last full calendar year) and one recent
   month, export to Excel/CSV and PDF: Income Statement (accrual **and** cash basis, by month),
   Balance Sheet, Trial Balance, General Ledger Summary, Cash Summary, Executive Summary, Bank
   Summary, Bank Reconciliation (each bank account), AR and AP Aging Detail, Tracking Summary,
   Budget Variance, Account Transactions for two or three busy accounts, and each saved custom
   report. Plans 02–11 use these as their acceptance fixtures (the figures go in the ops repo; the
   tests in this repo use made-up fixtures with the same shape).
2. **Budget.** Budget Manager → the "Overall Budget" → Export. Plan 04 imports this file.
3. **Products and services.** Sales → Products and services → Export (CSV). Plan 08 imports it.
4. **Contact groups.** Contacts → each group → export, or note the members. Plan 13.
5. **Quotes.** Export the one quote, or print it to PDF (plan 12 doesn't import quotes).
6. **Checks.** Purchases → Checks: export the list, so check numbers survive (plan 14).
7. **Custom report definitions.** Screenshot each saved custom report's layout and settings.
   Plan 02 describes them generically.
8. **History and notes.** Accounting → History and notes → export, for the audit trail.
9. **1099 history.** Contractor payment totals for past tax years (Xero's 1099 module was never
   set up, so this comes from Payable Invoice Detail filtered to the contractor group).

## What already exists (December 2026)

- **Reports:** P&L (accrual only), P&L by tracking, Balance Sheet, Trial Balance,
  General Ledger (one account), AR aging, AP aging. Since plan 01 they share a toolbar (date presets,
  compare periods, a column a month, tracking filter), CSV and PDF export, and Save as.
- **Features:** invoices, bills, expenses, deposits, transfers, manual journals, recurring
  invoices, bank feeds and reconciliation, bank rules, billable expenses, tracking categories,
  find and recode, invoice share links, Xero import (files and API).
- **Already in `BACKLOG.md`, not repeated here:** credit notes, prepayments and overpayments;
  due dates on bills; recurring bills; a reconciliation report (now plan 06).

## Plans, in build order

| # | Plan | Replaces in Xero | Size | Status |
|---|------|------------------|------|--------|
| 01 | [Report framework](01_REPORT_FRAMEWORK.md) | Date ranges, compare periods, filters, export, saved custom reports | M | ☑ built (branch `xero-parity-01-report-framework`) |
| 02 | [Profit and loss, full](02_PROFIT_AND_LOSS.md) | Income Statement: sections, gross profit, monthly columns, % of income, custom reports | M | ☑ built (Xero acceptance check outstanding, see `BACKLOG.md`) |
| 03 | [Cash basis](03_CASH_BASIS.md) | "Accounting basis: Cash" on every P&L-type report | L | ☑ built (Xero acceptance check outstanding, see `BACKLOG.md`) |
| 04 | [Budgets](04_BUDGETS.md) | Budget Manager, Budget Summary, Budget Variance | M | ☑ built (import layout unchecked against a real export, see `BACKLOG.md`) |
| 05 | [Ledger reports](05_LEDGER_REPORTS.md) | Account Transactions, Account Summary, GL Summary, GL Detail, Journal Report, Trial Balance by date range, Owner's Equity Summary, GL Exceptions | M | ☑ built |
| 06 | [Bank reports](06_BANK_REPORTS.md) | Bank Summary, Bank Reconciliation (summary/detail), Duplicate Statement Lines, Uncoded Statement Lines | M | ☑ built (shareable uncoded lines left out) |
| 07 | [Cash flow reports](07_CASH_FLOW_REPORTS.md) | Cash Summary, Business Cash Flow Summary, Short-term cash flow projection | M | ☑ built |
| 08 | [Products and services](08_PRODUCTS_AND_SERVICES.md) | Item catalogue on invoice lines, Sales by Item | M | set aside |
| 09 | [Sales and purchases reports](09_SALES_AND_PURCHASES_REPORTS.md) | AR/AP Aging Detail, Receivable/Payable Invoice Summary and Detail, Customer Invoice Activity, Supplier Bill Activity, Contact Transactions Summary, Income and Expenses by Contact, Billable Expenses Outstanding, customer statements | M | ☑ built |
| 10 | [Executive summary and dashboard](10_EXECUTIVE_SUMMARY.md) | Executive Summary, Business snapshot, Management Report pack, account graphs | M | set aside |
| 11 | [Tracking summary](11_TRACKING_SUMMARY.md) | Tracking Summary, "Compare Class" and "Compare Event Year" P&L formats | S | ☑ built |
| 12 | [Tax: 1099 and sales tax](12_TAX_1099_AND_SALES_TAX.md) | 1099 report, Sales Tax Report, Tax Reconciliation | M | set aside |
| 13 | [Contact groups](13_CONTACT_GROUPS.md) | Contact groups (used today: customers, suppliers, contract labour) | S | set aside |
| 14 | [Checks](14_CHECKS.md) | Purchases → Checks: numbered checks, printing | S | set aside |
| 15 | [Books control](15_BOOKS_CONTROL.md) | Financial year, lock dates, History and notes, Assurance dashboard | M | ☑ built (year end day left out, see `BACKLOG.md`) |
| 16 | [Quotes and purchase orders](16_QUOTES_AND_PURCHASE_ORDERS.md) | Quotes (rarely used), purchase orders (unused) | M | set aside |

Sizes: S is a day or less, M is a few days, L is a week or more.

**Set aside for later** (December 2026): 08 products and services, 10 executive summary,
12 1099 and sales tax, 13 contact groups, 14 checks, and 16 quotes. Where an active plan mentions
one of these (an item column, a contact-group filter, a dashboard card), leave that part out.

**Active order:** 01 → 02 → 03 → 04 → 05 → 06 → 07 → 09 → 11 → 15. Plan 15's financial-year
setting is tiny and plan 01's presets want it, so it may be pulled forward as the first commit
of plan 01.

## Seen in Xero, deliberately not planned

- **Inventory** (tracked items, backorders, Inventory Item reports): not used. Plan 08 covers
  untracked items only.
- **Fixed assets**, Depreciation and Disposal schedules, Fixed Asset Reconciliation: never set up.
  If a depreciating asset turns up, a yearly manual journal will do.
- **Payroll** runs in Gusto, which posts its own journals.
- **Expense claims**, **Projects**, **Online payments** (Stripe on invoices), **Online bill
  payments**, **Hubdoc / Documents inbox** (empty): not used.
- **Analytics:** industry benchmarks, business health scorecard and performance dashboards
  depend on Xero's data. The few charts worth having are in plan 10.
- **Cash Validation Customer Report** is an accountant-side Xero tool.
- **Automatic US sales tax** (Avalara-style rates by address): never turned on. Plan 12 covers
  the report on hand-entered rates only.
