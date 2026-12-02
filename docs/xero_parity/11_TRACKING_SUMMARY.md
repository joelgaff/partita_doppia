# 11 — Tracking summary

Xero's Tracking Summary report and the "Compare Class" / "Compare Event Year" P&L formats.
Small, because P&L by tracking already does most of it. Depends on plans 01 and 02.

## What Xero has

- **Tracking Summary**: for one tracking category, each option's income, expenses and net, for a
  period. A summary table with no account rows, plus "Unassigned".
- **P&L "Compare Class" / "Compare Event Year"** (common formats): the Income Statement with one
  column per option of the category, with account rows. That's our P&L by tracking.
- **Filter "not assigned"** (the saved "Class not assigned" report): see plan 02.
- Tracking also filters Account Transactions, aging detail and the registers (plans 05 and 09
  via plan 01's filter).
- Two categories in this organisation: **Class** and **Event Year**. Xero allows two active
  categories. A report can split by one and filter by the other (e.g. columns by Class, filtered
  to one Event Year).

## What we have

`Reports::ProfitAndLossByTracking` (one column per option, plus Unassigned, with the ledger net
income as a check figure).

## Design

- Move P&L by tracking onto plan 02's sections (Gross Profit etc.) and plan 01's toolbar, so it
  gains basis, filters (split by one category, **filter by the other**), export and saving. Then
  it **is** the P&L with `split: :tracking` and a `category_id`. Keep its URL, and link it from the
  P&L sidebar as "Compare <category name>" for each active category, the way Xero lists them.
- `Reports::TrackingSummary`: the same data rolled up to Income / Expenses / Net per option.
  One table, with columns optionally split by period (e.g. each Event Year option × last three
  years).
- Option ordering: the option's position, then name. Archived options are hidden unless they
  have figures in the window.

## Tests first

1. P&L split by Class, filtered to one Event Year option: each cell equals the P&L filtered by
   both options.
2. Tracking Summary net per option equals the P&L-by-tracking net income column. Unassigned
   included. The totals equal the ledger P&L.
3. Cash basis on the split P&L (plan 03): a half-paid invoice splits half into its option's column.

## As built

- `Reports::ProfitAndLossByTracking` is now a `Reports::ProfitAndLoss` whose columns are the
  category's options (an `OptionPeriod` each), Unassigned and Total: so it has the sections, gross
  profit, cash basis, zero rows, and the toolbar's tracking filter for the other category. Lines
  are read once and dealt into the columns. Same URL; Reports lists "Compare <category>" for each.
- `Reports::TrackingSummary` (a subclass) rolls the same columns up to income, expenses and net.
- Options run by position then name; an archived option shows only while it holds figures.
- Not built: the summary split by period (one table for one range), and the P&L page itself has
  no "split by tracking" choice: the two reports link to each other instead.

## Prompt

> Build plan 11 in `docs/xero_parity/11_TRACKING_SUMMARY.md`: move P&L by tracking onto the
> plan 01/02 framework (sections, basis, split by one category while filtering by the other,
> export, save, "Compare <category>" links), and add a Tracking Summary report. Tests first.
