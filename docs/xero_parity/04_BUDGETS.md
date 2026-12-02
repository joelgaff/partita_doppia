# 04 — Budgets

Xero's Budget Manager, Budget Summary and Budget Variance. Both reports are among this
organisation's favourites. Depends on plans 01 and 02.

## What Xero has

- **Budget Manager** (Reporting → Budget Manager): pick a budget ("Overall Budget" is the
  default; more can be added, optionally per tracking option), a start month and a period
  (12 months). It's a grid: rows are P&L accounts grouped by section (Income, Less Cost of Sales,
  Less Operating Expenses), columns are months, every cell an editable amount, with section totals
  and a Total row. Row tools: copy a value across, increase by % per month. Buttons: Import, Export
  (to a spreadsheet), Save, Cancel. Balance sheet accounts can be budgeted too, but rarely are.
- **Budget Summary**: the budget as a report. Same layout as the P&L (plan 02 sections), one
  column per month of the chosen budget and range.
- **Budget Variance**: for a period, each P&L row with **Actual**, **Budget**, **Variance**
  and **Variance %**. Optional year-to-date columns, same four again. Also a P&L common format,
  "Current fiscal year by month – actual and budget".

This organisation has one budget, "Overall Budget", with figures from late 2025 onwards.
Export it before access ends (README checklist step 2).

## What we have

Nothing.

## Design

### Models

- `Budget` (organisation, `name`, `tracking_option_id` optional, a "budget for one event"):
  `has_many :budget_lines`.
- `BudgetLine` (budget, `account_id`, `month` as the first day of the month, `amount` decimal).
  Unique on `[budget_id, account_id, month]`. An amount is entered in the account's natural sign
  (income positive, expense positive), the way the P&L shows it.
- Name the entity, not the value: no `Month` table, `month` is a date column on the line.

### Budget Manager UI

- `BudgetsController` (index, new, create, edit, update, destroy), under Reports.
- The edit page is a grid: `form_with` over the lines, one number input per cell. A `budget-grid`
  Stimulus controller keeps the row and column totals live and handles "fill right" (copy the
  first value across) and "grow by %". The save posts the whole grid, and `Budgets::SaveGrid`
  upserts the changed cells in one transaction.
- Wide grid: the first column is sticky and the grid scrolls inside its own container.
  On phones, show one month at a time with a month picker. The full grid is a desktop task.
- Archived accounts are hidden from the grid, unless they already hold budget figures.

### Import and export

- `Imports::XeroBudgetService` reads Xero's Budget Manager export as-is (the CSV/Excel layout:
  first column "Account" as "Name (Code)", then one column per month with a "Mon-YY" header),
  matching accounts by code, falling back to name. Its test runs against a fixture
  `test/fixtures/files/xero/budget.csv` with made-up figures **in the real header layout**.
  Copy that layout from the export when you make it.
- Export: the same layout back out (CSV), so a round trip is lossless.

### Reports

- `Reports::BudgetSummary`: P&L sections (plan 02), values from `BudgetLine` instead of the
  ledger. Columns are months.
- `Reports::BudgetVariance`: for each P&L row and the computed lines, actual (plan 02, honouring
  basis from plan 03), budget, variance (actual − budget, with the sign flipped for expense rows
  so a positive variance is always good, as Xero shows it) and variance % (blank when budget is
  0). Optional YTD block.
- A P&L option `budget_id`: adds a Budget column beside each month ("actual and budget").

## Tests first

1. `BudgetLine` validations: unique per account and month, month normalised to the first of the month.
2. `Budgets::SaveGrid`: creates, updates, and deletes a cell set to blank. Totals.
3. `Imports::XeroBudgetServiceTest`: the fixture imports. Unknown accounts are reported, not
   created. Re-import replaces the figures.
4. `Reports::BudgetVarianceTest`: income over budget gives a positive variance, expense over
   budget a negative one, zero budget a blank %.
5. A controller and system test for the grid: edit a cell, the total updates, save persists.

## As built

- `Budget`, `BudgetLine`, `Budgets::Grid`, `Budgets::SaveGrid`, `Budgets::CsvExport`,
  `Imports::XeroBudgetService`, `Reports::BudgetSummary`, `Reports::BudgetVariance`, the `budget_id`
  option on the profit and loss, and the Budget Manager under Reports → Budgets. `CLAUDE.md` has the
  working notes.
- The importer was written from the layout described above, not from a real export: none had been
  made yet. It finds the heading row wherever it is and passes over titles, section headings and
  totals, so it should take the real file; check it against one (`BACKLOG.md`).
- A zero in an imported file is an empty cell. CSV only: a spreadsheet is saved as CSV first.
- A budget for one tracking option is compared with that option's actuals.
- Only profit and loss accounts are budgeted.

## Prompt

> Build plan 04 in `docs/xero_parity/04_BUDGETS.md`: `Budget` and `BudgetLine`, a Budget Manager
> grid (Stimulus live totals, fill right, grow by %), an importer for Xero's budget export and
> a matching CSV export, and the Budget Summary and Budget Variance reports on the plan 01/02
> framework. Tests first. Use the real Xero export (in the ops repo) only to copy its header
> layout into a made-up fixture.
