# Backlog

Open items, roughly in priority order. Nothing here blocks daily use.

**Xero parity:** the reports and features Xero has that this app doesn't are planned in
`docs/xero_parity/` (index and build order in its README, one plan per feature, each ending in a
prompt). Do its "before Xero access ends" export checklist before the subscription lapses.

**Ideas from Freshbos:** what is worth taking from another self-hosted books app is in
`docs/FRESHBOS_IDEAS_PLAN.md`, in the order to do it: recurring expenses, receipts by email (then
scanning), an MCP server on the API, then the small ones. Nothing in it is started.

## Books
- [ ] **Full history from Xero (2019 →).** Re-export invoices, bills and contacts with the date range opened, export the Journal report for the whole period, bundle them and run `bin/xero-prod import`. The importers are ready; the current prod bundle is the 2025 slice.
- [ ] **Credit notes, prepayments, overpayments.** No model yet; they import from the Journal report as plain journal entries. Add them as document types when one is needed (`Documentable` interface in CLAUDE.md).
- [ ] **Fee-net payments on the reconcile page.** A bank line that is an invoice payment net of a processor fee (Stripe, RunSignUp) can't be split into "payment + fee" because the fee is not a bank movement. Xero handles it with an adjustment on the match screen. Workaround today: match the invoice for the net amount and record the fee as an expense, or edit the invoice.
- [ ] **Tax rates are hand-entered.** The importer exists (`tax_rates.csv` in a bundle) but nothing seeds them from Xero automatically.


## Reports
- [ ] **Report layout editing.** A saved report can be renamed and can hide sections. Reordering rows, formula rows, text blocks and a compact view (Xero's Edit layout and Insert content) are not built.
- [ ] **Account transactions: grouping and columns.** One block an account only: no grouping by contact or tracking, and source, reference and contact always show. No contact filter on the toolbar.
- [ ] **The all-accounts ledger is one page.** `account_id=all` draws every posting in the range at once; a long range on full books wants paging, or a streamed CSV.
- [ ] **Owner's equity summary has no comparison columns.**
- [ ] **Journal report's source isn't kept by a saved report.**
- [ ] **Common formats and an average column.** Xero's one-click column presets ("Current and previous 3 months") and "Monthly average" are not built; the toolbar's settings reach the same columns by hand.
- [ ] **Contact and account filters have no toolbar field.** `Reports::Options` and `Reports::LineSource` take `contact_id` and `account_ids`; no report offers them yet.
- [ ] **Tax that can't be reclaimed, on a document with several accounts.** The ledger adds it to the first line's account; a tracking-filtered report adds it to each line's own. Totals agree, single accounts can differ.
- [ ] **The financial year ends on a month's last day.** Xero also takes a day of the month; `financial_year_end_month` is all there is.
- [ ] **Excel and Google Sheets export.** CSV and PDF only.
- [ ] **Check the profit and loss against Xero.** For a closed year, every section total and net profit should match Xero's accrual Income Statement to the cent, on books holding the full import. Not done yet: needs the golden exports (`docs/xero_parity/README.md`) and the full history imported.
- [ ] **A new account's section.** The "Profit and loss section" select is on the edit form only; an account made by hand starts in Income or Expenses.
- [ ] **Seed the saved reports.** Write the YAML of the Xero custom reports in the ops repo and run `reports:seed_saved` (a cash-basis one carries `basis: cash` in its options).
- [ ] **Check cash basis against Xero.** The cash-basis monthly income statement for a closed year should match Xero's month by month, on books holding the full import. Run `documents:audit` first: it lists the journals cash basis will misread. List what differs and decide each one.
- [ ] **Journals imported before the cash basis flag.** Manual journals pulled from Xero before `cash_basis` existed all show on cash basis; pulling again from Settings → Xero sets each from Xero's own flag. Xero's Journal report file doesn't carry the flag at all.
- [ ] **Cash figures don't link anywhere.** The general ledger is accrual, so a cash basis report's figures are plain text. Account Transactions on cash basis would give them somewhere to go (`docs/xero_parity/05_LEDGER_REPORTS.md`).
- [ ] **Credit notes and overpayments on cash basis.** Neither exists yet; when they do, applying one must recognise its share of the lines the way a payment does (`Reports::CashBasisSource`).
- [ ] **A journal on receivables or payables that shows on cash basis.** The cash balance sheet takes it off earnings while the cash profit and loss still counts its other side, so the two disagree by that amount until the journal is unticked. `documents:audit` lists them; the form could warn.
- [ ] **Check the budget import against a real Xero export.** `Imports::XeroBudgetService` was written from the layout the plan describes ("Name (Code)", a column a month headed `Jan-26`), with a made-up fixture. Export the Overall Budget from Xero's Budget Manager, keep it in the ops repo, import it, and compare the Budget Summary with Xero's.
- [ ] **Budget import takes CSV only.** Xero also exports a spreadsheet; it has to be saved as CSV first.
- [ ] **Budgets cover profit and loss accounts only.** Xero lets balance sheet accounts be budgeted too.
- [ ] **A total-budget column on a monthly profit and loss.** With a budget chosen each month gets a Budget column, but the Total column adds up the actuals only.
- [ ] **Budget grid on a long chart.** Every income and expense account is a row; there is no filter to the accounts that hold figures.
- [ ] **Cash projection extras.** No export or saved version, no compact tile on the dashboard (`docs/xero_parity/10_DASHBOARD.md`), and recurring bills are not in it because there are none yet.
- [ ] **Cash summary's average is a tick, not a comparison.** Xero offers it under "Compare with"; here it is "Monthly average (year to date)" under More, with no up or down arrows on the variance.
- [ ] **Statements go one at a time.** No batch of statements for every customer who owes, and a statement email takes no message of its own.
- [ ] **Aging buckets by calendar month.** Buckets are 7, 14, 30 or 60 days wide; Xero also ages by month.
- [ ] **Register detail has no item column.** It waits for items (`docs/xero_parity/08_ITEMS.md`).
- [ ] **Tracking summary by period.** One range only; Xero can set each option against several periods.
- [ ] **The tracking filter offers the category the columns are split by.** On the P&L by tracking the toolbar lists every category; filtering by the one being compared just empties the other columns.
- [ ] **The audit log misses some things.** Bank feed and Xero connection changes, bank rules, tracking categories, budgets and tax rates write no history line. Notes on documents are still only on the document.
- [ ] **An import file can still rewrite documents dated after the lock date.** Decided: imports stay let through the lock date, so a closed year can be loaded late, and `test/services/imports/closed_year_import_test.rb` holds that such a load changes nothing dated after it (only the invoice counter moves forward). What is left: importers match by Xero number, so a file that itself carries later rows rewrites those documents, and only the run is in the history. A flag for "this is a migration" set by the `xero:` tasks and the Xero pull would close it.
- [ ] **The content security policy allows inline styles.** The views carry `style` attributes throughout; moving them to classes would let `style-src` drop `unsafe-inline`. Not checked in the iOS app, which loads the same pages in a web view.

## Reconcile and banking
- [ ] Bank rule ordering UI (rules apply in `position` order; there is no drag-to-reorder yet).
- [ ] SimpleFIN pending transactions are skipped; consider showing them greyed out.
- [ ] **Uncoded statement lines, shareable.** A public page listing unreconciled lines with a comment each (`docs/xero_parity/06_BANK_REPORTS.md`); left for a separate ask.
- [ ] **Bank reconciliation: money from before the first statement line.** It is taken as cleared. Imported history that never met a statement line is therefore never listed as outstanding; the difference line is where it would show.
- [ ] **Duplicate statement lines link to the document, not the line.** The reconcile page can't be filtered to a group of lines, so the report only points at Reconcile.

## Documents
- [ ] Recurring bills (recurring invoices exist).
- [ ] Attachments on deposits and transfers in the UI (the model already supports them).

## Platform
- [ ] Multi-tenant membership and switching (structure is ready; single-tenant today).
- [ ] Cloudflare caching rules, uptime monitoring on `/up`, off-site SQLite backup (see DEPLOY.md).

## The API (`docs/API_PLAN.md`)

- [ ] **A token outlives a quiet removal at the hub.** Someone removed at Launchpad loses their tokens only when they next open the pages and are refused. Until then the token works. With one person this is moot; before a second person gets a token, either have the hub tell this app, or refuse a token whose person hasn't been seen signed in for some weeks.
- [ ] **Tokens never expire.** Revoking is by hand. Decide whether a token should carry an end date.
- [ ] **Which address the rate limit counts.** It goes by `request.remote_ip`. If production traffic arrives through Cloudflare's proxy without its ranges being trusted, every caller shares one bucket. Log `request.remote_ip` on one production API request to find out.
- [ ] **`updated_since` on a document misses a payment.** Recording or removing a payment doesn't touch the document's `updated_at`, so a caller syncing invoices by `updated_since` won't see its balance change; they must read `/payments` too. Touching the document from the payment would fix it.
- [ ] **No search across documents.** Invoices and bills are found by `number`; there is no `q` over reference, memo or party name yet.
- [ ] **Attachments are named, not served.** A document lists its attachments' file names; there is no address to download one.
- [ ] **A report's rows have no ceiling.** The API refuses a report over more than 10 years or split into more than 36 columns, but account transactions for every account, or the journal report, over ten busy years is still one very large answer. Page the rows if it ever matters. The report pages have neither limit.
- [ ] **A token reads everything its person can.** Contacts' details (tax numbers included) and the whole books go wherever a token goes. Fine for one owner and their own agent; before handing a token to a third-party tool, add narrower scopes.
- [ ] **What a write leaves out of the history.** A tracking option, a bank rule's conditions and a budget's figures change without a line of their own (the category, the rule and the budget have one). The pages are the same.
- [ ] **How much a request may carry.** The API caps a statement at 5 MB and 5,000 lines and a document at 500 lines; what the server in front of it accepts was not checked, nor how the OFX parser behaves on a hostile 5 MB file.
- [ ] **The email cap counts requests.** 30 an hour a person, at most 10 addresses each. The invoice page has neither limit.
- [ ] **Share links are not in the API.** Its rule is that a share token is never served, and a link nobody can read back is no use. Decide whether a write token may be handed the link it makes.
- [ ] **Two ways a token still reaches the memory.** A bank rule a token wrote, once the nightly feed or a person's import applies it, makes expenses that look like a person's coding (nothing ties an expense to the rule that made it). And renaming a contact through the API moves that contact's expenses to another payee's key. Both are in the history (the rule, the contact), neither in the document's.
- [ ] **A line tagged by a rule keeps the tag when the rule is switched off.** It is no longer suggested, but `bank_rule_id` stays on the line.
- [ ] **A suggestion read costs the books, not the line.** One line's suggestions load every open invoice and bill, every transfer and every reconciled line, as the reconcile page does for a page of rows. Fine at this size; a flag column instead of reading `document_events` JSON if the history grows large.
- [ ] **Memory suggestions serve past memos and bill-to customers to a read token.** Same organization, already readable on the documents; a new way to read them.
- [ ] **Whether a token's work should ever teach the memory.** Today none of it does, a confident suggestion it accepted included. If an agent comes to do most of the reconciling, the memory will stop learning new payees until a person codes them three times.
- [ ] **No accept-everything-confident in the API.** Left out on purpose: one request a line, one history line each.
