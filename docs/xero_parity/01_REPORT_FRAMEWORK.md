# 01 — Report framework

The parts every Xero report shares, built once so plans 02–12 are mostly queries and views.

## What Xero has

Every report in Xero's new report viewer has the same toolbar and footer:

- **Date range**, with presets ("This month", "Last month", "This quarter", "This financial year",
  "Last financial year", month to date, year to date) and editable from/to dates.
- **Compare with**: none, the previous 1–11 periods (month, quarter or year), or a per-column
  average ("Monthly average (YTD)" on Cash Summary). A Variance column appears when comparing.
- **Filter**: by tracking category option (in this organisation: Class, Event Year), or by
  account or contact on the reports where that makes sense.
- **More**, a panel of options: accounting basis (Accrual / Cash), "include accounts with zero
  balance or activity", and show/hide accounting basis, account codes, decimals, percentage of
  income, a Total column, and a Year to date column.
- **Update** reruns the report with the chosen settings.
- **Footer**: Edit layout (rename and reorder sections and rows, add formula rows), Insert content
  (notes, text blocks), Compact view toggle, **Save as** (a custom report with a name, which
  appears under Reports → Custom), **Export** (Excel, PDF, Google Sheets).
- **Common formats**, in a left sidebar: one-click presets that set columns (e.g. "Current and
  previous 3 months", "Current fiscal year by month", "Month to date comparison", "Year to date
  comparison", "Compare Class", "Compare Event Year").
- **Drill-down**: every amount is a link to the transactions behind it (Account Transactions,
  filtered to that account and period).
- **Header block**: report title, organisation name, "For the month ended …", basis line.

## What we have

`Reports::BaseReport` (organisation, from, to, `account_balance` by summing Plutus amounts),
`Reports::BaseController#parse_range`, a shared `reports/_date_range_form` partial, and one
controller plus view per report. No columns, no comparison, no basis, no export, no saved reports.

## Design

### Periods and columns

- `Reports::Period` is a value object (`from`, `to`, `label`), with `Reports::Period.preset(name,
  today:, fiscal_year:)` for the presets, and `#previous(n, unit)` for comparison.
- `Reports::Columns` builds the ordered column list from params: the main period, plus
  `compare: { count:, unit: :month|:quarter|:year }`, plus the optional extras (`:total`,
  `:ytd`, `:variance`, `:percent_of_income`, `:average`). "By month across a range" is the
  same structure: `split: :month` turns a range into one column per month.
- Reports compute **one value per (row, column)**. Change `BaseReport#account_balance(account)`
  to `#balances(column)`: **one grouped SQL query per column** (`SUM` of debit and credit amounts
  grouped by `account_id`, joined to entries within the date window), not one query per account.
  Today's per-account loop won't survive 12 columns × 150 accounts.
- The fiscal year comes from plan 15 (`OrganizationSettings#financial_year_end_month`). Until
  that exists, use January to December.

### Options object

`Reports::Options` is a small `ActiveModel::Model` holding: `from`, `to`, `preset`, `compare_count`,
`compare_unit`, `split`, `basis` (`accrual`/`cash`; cash arrives in plan 03), `zero_rows`,
`show_codes`, `decimals`, `percent_of_income`, `total`, `ytd`, `tracking_option_ids`,
`account_ids`, `contact_id`. Built from params by `Reports::BaseController#report_options`,
serialised back to a query string for links, drill-downs and saving.

### Filters

A tracking filter needs line-level data, because tracking lives on lines and not on ledger
amounts. Generalise what `Reports::ProfitAndLossByTracking#cells_by_option` already does into
`Reports::LineSource`: it yields (account, date, amount, tracking option ids, contact) for
`LineItem`s on `Document.posted` and for `JournalLine`s. When a tracking filter is on, a report
reads from `LineSource`. When it is off, it reads ledger amounts, and the test suite asserts the
two agree (the check figure that P&L by tracking already shows).

### Drill-down

Every amount renders through one helper, `report_amount(value, account:, column:)`. It links to
Account Transactions (plan 05) with the account, the column's dates and the active filters.

### Export

- **CSV**: each report object answers `#to_table`, rows of cells (a header row, then
  section/row/total rows with a `kind` the CSV writer ignores). `Reports::CsvExport` writes it.
  `respond_to format.csv` in each report controller.
- **PDF**: reuse whatever `InvoicePdf` uses. Render the same view with a print layout.
  A `format.pdf` per report.
- **Print**: a print stylesheet, so the browser's print works without the PDF.

### Saved reports ("Save as", Reports → Custom)

- `SavedReport` (organisation, `report_type` from a fixed list, `name`, `options` as JSON, `layout`
  as JSON, `favorite` boolean). Routes: `resources :saved_reports` under `reports`.
- Running a saved report = redirect to the report's path with its options. Layout (renamed
  sections, hidden rows) is applied by the view from `layout`.
- The Reports index gains a **Favorites** row and a **Custom** list (Xero's Reports home has
  both). Keep Edit layout small: rename the report, hide or show sections. Leave formula rows
  out unless a real need appears.

### UI

- Toolbar partial `reports/_toolbar` (Turbo frame around the report body; changing a setting
  reloads only the frame, and the URL updates with `data-turbo-action="advance"`).
- A `report-options` Stimulus controller for the More panel and the presets.
- Wide reports scroll horizontally inside their own container, with the first column sticky,
  so the page itself never scrolls sideways (there's a responsive plan in `docs/RESPONSIVE_PLAN.md`).
- The iOS app: give every report a `page_title`. Export links open in the native share sheet.

## Tests first

1. `Reports::PeriodTest`: presets against a fixed `today` (month, quarter, year, fiscal year
   starting in a non-January month), `previous(3, :month)` across a year boundary, `split: :month`
   for a partial first month.
2. `Reports::BaseReportTest`: `balances(column)` for asset, liability, revenue, expense and contra
   accounts, over a period, equals today's `account_balance`. One query per column
   (`assert_queries_count`).
3. `Reports::LineSourceTest`: with no filter, the sum by account equals the ledger for the same
   window (posted documents only, drafts and voided excluded, journals included).
4. `Reports::CsvExportTest`: header, section and total rows; amounts unformatted (plain decimals).
5. Controller tests: every report answers `.csv`. Options round-trip through the query string.
6. `SavedReportTest` and its controller test: save, run, favourite, rename, delete, scoped to
   `Current.organization`.

## Prompt

> Build plan 01 in `docs/xero_parity/01_REPORT_FRAMEWORK.md`: the shared report framework
> (periods and presets, comparison columns, options object, line source for tracking filters,
> drill-down helper, CSV/PDF export, saved reports). Tests first. Move the existing reports
> (P&L, P&L by tracking, balance sheet, trial balance, general ledger, agings) onto it without
> changing their figures; their existing tests must still pass. Don't build new reports yet.
