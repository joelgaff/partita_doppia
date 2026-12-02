# 02 — Profit and loss, full

Xero's Income Statement, with its sections, gross profit, column layouts and saved variants,
built on our P&L. Depends on plan 01. Cash basis is plan 03.

## What Xero has

The Income Statement (Profit and Loss) groups accounts into sections, using the Xero account type:

```
Income                      ← Revenue, Sales
  4700 - Timing Services          …
  Total Income
Cost of Goods Sold          ← Direct Costs
  …
  Total Cost of Goods Sold
Gross Profit                = Income − Cost of Goods Sold
Operating Expenses          ← Expense, Overhead, Depreciation
  …
  Total Operating Expenses
Operating Profit
Other Income                ← Other Income
Other Expenses              ← (non-operating expense accounts)
Net Profit
```

The row label is "code - name", and amounts link through to the transactions behind them.
The options are the plan 01 set: basis, zero rows, show codes, decimals, **percentage of
income** (each row as % of Total Income), Total column, **Year to date** column.

The common formats in the sidebar are: Budget Variance (plan 04), Current and previous 3 months,
Current fiscal year by month, Current fiscal year by month – actual and budget (plan 04), Month to
date comparison, Year to date comparison, Compare Class and Compare Event Year (plan 11).

Saved custom P&Ls in this organisation (described generically, because this repo is public):

1. **Income Statement, cash basis**: the default P&L with basis set to Cash.
2. **Income Statement, monthly, cash basis**: one column per month for the last 12 months
   ending this month, cash basis, codes shown.
3. **One yearly P&L per event** (five of these): one column per year, filtered to a single
   option of the Event tracking category.
4. **"Class not assigned"**: the P&L filtered to lines with **no** Class option.
5. **One P&L per event series**: a single period, filtered to one option.

## What we have

`Reports::ProfitAndLoss`: revenue rows and expense rows by Plutus type, one period, accrual basis.
`plutus_accounts.xero_type` holds Xero's type name (e.g. `REVENUE`, `DIRECT COSTS`, `OVERHEADS`,
`OTHER INCOME`) for accounts that came from a chart import. Accounts made by hand have none.

## Design

### Sections

- Add `Plutus::Account#report_section`, which derives the section from `xero_type` and falls
  back to the Plutus type: `income`, `cost_of_sales`, `operating_expense`, `other_income`,
  `other_expense`. Keep the mapping in one constant (`AccountSections::XERO_TYPES`), with a
  test for every Xero type name Xero's chart export can produce (Revenue, Sales, Other Income,
  Direct Costs, Expense, Overhead, Depreciation; balance sheet types map to nil).
- The account form gets a **Report section** select for revenue and expense accounts, writing
  `xero_type`, so a hand-made account can be put under Cost of Goods Sold. Importers keep
  writing `xero_type` as they do now.

### Report

- `Reports::ProfitAndLoss` builds `sections` (an ordered list of `Section(name, rows, total)`)
  plus computed lines: Gross Profit, Operating Profit, Net Profit. Each row holds one value per
  plan 01 column.
- `#percent_of_income(row, column)` = row ÷ Total Income for that column (blank when income is 0).
- A Year to date column = fiscal year start to the main column's end (plan 15 for the fiscal year).
- Keep `net_income` as the check figure the other reports use.

### Filters, including "not assigned"

The plan 01 tracking filter takes option ids, plus a special `none:<category_id>` value meaning
"no option of this category", which reproduces "Class not assigned". `Reports::LineSource`
handles both.

### Recreating the saved reports

After plans 01 and 03 exist, the custom reports above become `SavedReport` rows. Write a one-off
rake task, `reports:seed_saved`, that takes a YAML file (kept in the private ops repo, not here)
of name + options and creates them. Nothing installation-specific goes into this repo.

## Tests first

1. `AccountSectionsTest`: every Xero type maps to the right section. A hand-made revenue
   account with no `xero_type` lands in Income, an expense one in Operating Expenses.
2. `Reports::ProfitAndLossTest`: a fixture chart with sales, direct costs, overheads and other
   income gives the right Gross Profit, Operating Profit and Net Profit. Net Profit equals the
   old `net_income`.
3. Monthly split over 12 months: each column's net profit equals a single-period report for that
   month.
4. Percent of income: rounded to one decimal place, blank when income is zero.
5. Tracking filter: one option, and "not assigned". The two together sum to the unfiltered
   report.
6. CSV export matches the on-screen sections.

## Acceptance against Xero

Using the golden exports in the ops repo: for the closed year, every section total and Net
Profit matches Xero's accrual Income Statement to the cent. Any difference is explained in
writing (an import gap, a known Xero quirk) before calling the plan done.

## Prompt

> Build plan 02 in `docs/xero_parity/02_PROFIT_AND_LOSS.md` on top of the plan 01 framework:
> P&L sections from the Xero account type (Income, Cost of Goods Sold, Gross Profit,
> Operating Expenses, Other Income/Expenses, Net Profit), a Report section select on the account
> form, percent of income, a YTD column, monthly columns, and the tracking "not assigned" filter.
> Tests first. Then add the `reports:seed_saved` rake task that reads saved-report definitions
> from a YAML file path.
