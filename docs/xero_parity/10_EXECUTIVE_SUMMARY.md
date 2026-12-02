# 10 — Executive summary and dashboard

Xero's Executive Summary report, the Management Report pack, and the charts worth keeping from
Business snapshot / Analytics. Depends on plans 01–03, 07 and 09.

## What Xero has

**Executive Summary**: one column for the month, a comparison column ("Compare with 1 month"),
and Variance. Rows:

```
Cash          Cash received · Cash spent · Credit card payments · Surplus (deficit) · Closing bank balance
Profitability Income · Direct costs · Gross profit (loss) · Other income · Expenses · Profit (loss)
Balance Sheet Debtors · Creditors · Net assets
Sales         Number of invoices issued · Average value of invoices
Performance   Gross profit margin (%) · Net profit margin (%) · Return on investment (p.a.) (%)
Position      Average debtor days · Average creditor days · Short term cash forecast ·
              Current assets to liabilities · Term assets to liabilities
```

**Management Report**: a pack of six reports with a cover page and contents (Executive Summary,
Income Statement, Balance Sheet, Cash Summary, AR and AP aging), exported as one PDF.

**Business snapshot** and **Analytics** (accounts, cash and profitability graphs): charts of
income vs expenses by month, cash in and out with bank balance, profit margin over time, top
customers and suppliers. Benchmarks and scorecards are not worth recreating (README).

## What we have

`DashboardController#index` (the signed-in landing page) with KPI cards. A `kpi-grid` style
on the Reports index.

## Design

### Executive Summary

`Reports::ExecutiveSummary`, one value per plan 01 column for each metric. Each metric is a
small method with a one-line formula comment, composed from other report objects, never
re-querying in its own way:

| Metric | Source |
|--------|--------|
| Cash received / spent, surplus | `Reports::CashSummary` (plan 07) |
| Credit card payments | Cash Summary's Other Cash Activity on credit-card accounts |
| Closing bank balance | `Reports::BankSummary` (plan 06) |
| Income, direct costs, gross profit, other income, expenses, profit | `Reports::ProfitAndLoss` sections (plan 02) |
| Debtors, creditors | AR, AP control account balances at period end |
| Net assets | Balance sheet assets − liabilities |
| Invoices issued, average value | `Document.posted` invoices dated in the period |
| Gross / net margin | gross profit ÷ income, profit ÷ income |
| ROI p.a. | annualised profit ÷ net assets (as Xero defines it; record the formula in the code) |
| Debtor days | AR at period end ÷ (income in period ÷ days in period) |
| Creditor days | AP at period end ÷ (direct costs + expenses ÷ days) |
| Short-term cash forecast | AR due within 30 days − AP due within 30 days (plan 07 projection) |
| Current assets to liabilities | current assets ÷ current liabilities (by `xero_type`) |
| Term assets to liabilities | non-current assets ÷ term liabilities |

Ratios show "-" when the denominator is zero. Variance = current − comparison, and % where
meaningful. Copy the definitions from Xero's help text (search "Executive Summary report Xero"),
and note in the code where we differ.

### Management Report pack

`Reports::PackController#show` renders the six reports in one print layout with a cover page
(organisation name, period, basis) and page breaks. Its PDF is the same document. Options:
period, basis, and which reports to include (checkboxes, remembered as a `SavedReport` of type
`pack`, plan 01).

### Dashboard charts

Replace or extend the dashboard cards with:

- Income vs expenses, last 12 months (bars, from plan 02 monthly columns).
- Cash in, cash out, bank balance, last 12 months (plan 07).
- The short-term cash projection mini chart (plan 07).
- Top 5 customers by income and top 5 suppliers by spend, this fiscal year (plan 09 income and
  expenses by contact).

Inline SVG rendered server-side from a `ChartHelper`, no JS chart library. Follow the `dataviz`
skill for colours, axes and dark mode. Each chart links to its report.

## Tests first

1. Each Executive Summary metric against a hand-computed fixture: margins, debtor and creditor
   days, ratios with zero denominators.
2. Executive Summary totals equal the P&L, balance sheet and cash summary totals for the same
   period.
3. Pack: all six sections render, and the PDF responds.
4. `ChartHelper`: renders an SVG with the right number of bars, accessible title and description,
   and no external requests.

## Prompt

> Build plan 10 in `docs/xero_parity/10_EXECUTIVE_SUMMARY.md`: the Executive Summary report
> composed from the P&L, balance sheet, bank, cash summary and aging report objects, a
> Management Report pack (one printable PDF), and server-rendered SVG charts on the dashboard.
> Tests first. Load the `dataviz` skill before writing chart code.
