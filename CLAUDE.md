# Partita Doppia — working notes for Claude Code

## Stack (fixed)
- Rails 8, **SQLite + Solid suite** (Queue/Cache/Cable). No Postgres/Redis/Sidekiq.
- Hotwire (Turbo + Stimulus). Server-rendered, minimal JS.
- Mail: **letter_opener** in dev, **MailerSend** (SMTP) in prod.
- Deploy: Hatchbox on Hetzner. CDN/DNS: Cloudflare. Storage: Active Storage → Hetzner Object Storage.

## What already exists (built by the foundation script — do NOT recreate)
- **Auth, two strategies behind one concern.** `Authentication#require_authentication`
  delegates by `Auth.mode`: **local** is the built-in passwordless login (rails-now's shape:
  `SessionsController` new → create emails a 6-digit code → verify → confirm → `session[:user_id]`;
  `User#issue_login_code!` / `#login_code_valid?` / `#clear_login_code!`, bcrypt digest, 10-minute
  TTL, five guesses, three sends per quarter hour; `SetupsController` creates the organisation and
  first user when none exist; `PeopleController` adds and removes users; `LoginMailer`).
  **launchpad** when the credentials carry a `launchpad:` block: the hub's JWT cookie
  (`LaunchpadAuthentication`, `Ee::Jwt`), users synced from claims, People and profile fields owned
  by the hub. `AUTH_MODE=local|launchpad` overrides in the environment. Tests run in launchpad mode
  (the test credentials carry the block) and set `AUTH_MODE=local` where they exercise the built-in
  flow.
- **Tenancy:** `Current.organization` resolved in `ApplicationController#set_organization`
  (single-tenant via `Organization.first` today). `Current.user` set on sign-in.
- Root route → `home#index` (a trivial signed-in landing page).

## Conventions
- **Content security policy** (`config/initializers/content_security_policy.rb`, enforced outside
  development): scripts from this app only, by nonce. No inline `<script>` and no inline event handlers:
  use a Stimulus action. The one exception is `onclick="window.print()"`, allowed by hash because the
  public invoice page loads no scripts. A system test reads the browser console for violations.
- **Hotwire-native by default.** Turbo Drive is on via importmap. Reach for `turbo_frame_tag`
  whenever a page updates one region rather than the whole page; use `turbo_stream` responses
  instead of `redirect_to` when appropriate; use Stimulus (`app/javascript/controllers/`) for
  any client-side state (add/remove nested rows, live totals, autocompletes). Full-page
  redirects are the fallback, not the default. Always use `dom_id(record, :section)` for
  frame IDs and stream targets — never handwritten strings.
- **Delegated types** for "same role, different attributes" modeling; keep superclasses lean
  (only universal FKs on the parent), type-specific attributes on the type tables.
  Every ledger transaction is a `Document` (organisation, contact, date, reference, totals,
  line items, payments, attachments) with `delegated_type :documentable` → `Invoice`, `Bill`
  (accrued to AP, takes payments), `Expense` (paid from a bank, Xero's Spend Money),
  `JournalEntry`. A type implements the `Documentable` interface: `ledger_legs(document)`,
  `ledger_description(document)`, `status`, `party_name`, `totals_for(document)`, `line_items?`,
  and for settleable types `settlement_legs(bank_account)` / `settlement_direction`. Document
  posts to the ledger; types never touch it. A `Document` has a `state`, `draft` or `approved`;
  only approved documents post, and `posted` (live and approved) is the scope for anything that
  counts money. A type answers `draftable?` (Invoice and Bill today): drafts are the default on
  create and `approve!` is the explicit step. `documents:audit` and `documents:state[...]` fix
  state on a server. Invoice numbers come from `OrganizationSettings#next_invoice_number`
  (prefix plus counter, Settings → Books); saving an invoice in the sequence advances it,
  numbers under another prefix are ignored. URLs use the document id (`/invoices/:id`),
  payments nest under `/documents/:id/payments`, and controllers subclass `DocumentsController`.
- **Shared behavior via concerns** with a common interface; let each type define divergent pieces.
- **Name entities, not values** (no `Year` table with a `year` column).
- **Tokenized public shares** (`has_secure_token` + unauthenticated token-scoped controller)
  instead of building logins for external/read-only users.
- **Route reads through `Current.organization`** — never a hardcoded id or `.first` outside
  `set_organization`. Keeps multi-tenancy a one-line change later.
- **Xero-native imports.** Every CSV importer accepts Xero's export format as-is. Header
  normalization strips leading `*` and lowercases. Xero fixtures live in
  `test/fixtures/files/xero/` and drive service tests. Full history comes from Xero's
  Journal report (`Imports::XeroJournalsService`): it posts everything the invoice and
  bill importers don't (spend/receive money, transfers, manual journals, conversion
  balances) and skips ACCREC/ACCPAY/payment journals unless told otherwise.

## Bank feeds and statements
- **SimpleFIN** (`SimpleFin::Client`, `SimpleFin::Sync`, nightly `SimpleFinSyncJob`): one `BankFeed` per
  organisation holds the encrypted access URL and the provider's account list; each `BankAccount`
  maps to a feed account by `feed_account_id`. Setup token → claim → access URL happens on the
  Settings → Bank feed page. Never render the access URL. History comes from "Pull history" on that
  page (`SimpleFin::Backfill` via `SimpleFinBackfillJob`, progress on the feed) or `bin/rails
  'simplefin:backfill[YYYY-MM-DD]'`: 90-day windows, about 20 a day, SimpleFIN's limit.
- **Statements** (`Imports::BankStatementService`) take a CSV or an array of row hashes; OFX/QFX
  files go through `Imports::OfxParser` (SGML 1.x and XML 2.x). Lines with the bank's own id
  (`external_id`) dedupe on it and adopt an earlier id-less CSV row; id-less rows dedupe on
  the composite index. Bank rules (`BankRule` with `BankRuleCondition` rows, all or any of which
  must hold; `Reconciliation::ApplyRules`) run after every import.
- **Reconcile** (`app/services/reconciliation/`): a `Payment` carries the `bank_transaction` it
  settled and a line carries at most one `document`; `Allocate` splits, `Unmatch` undoes,
  `Suggester` ranks (rule, then document or transfer match, then `Memory`), `Summary` compares
  ledger to statement balance. `PayeeKey` normalises a line's payee; `Memory` looks up how lines
  with that key were coded before and is confident after three agreeing codings, which earns a
  one-tap OK that re-reads the books before creating. The Create panel's "Why" becomes the line
  description and the document memo; `Document#why` is the memo unless it is only the bank's own
  words, and memory carries last time's why.
- **Billable expenses** (`docs/BILLABLE_EXPENSES_PLAN.md`): an Expense or Bill carries `billable_to`
  (a customer); an invoice `LineItem` carries `rebills` (the cost it picked up). Billed is derived:
  `Document#billed_on` is the live invoice, draft included, holding such a line, and `unbilled` is
  the scope without one. `Billing::PickUp` builds the invoice lines (markup on the unit price, tax
  and tracking copied, account from the cost account's pairing, else `OrganizationSettings#billable_income_account`, else the cost's
  own); `Contacts::BillableExpensesController` renders them as templates in a Turbo frame under the
  invoice form, and `billable_controller.js` hands a ticked cost's rows to the line-items controller.
  Reconcile's Create panel and `Memory` carry `billable_to` too, and a rule or memory suggestion's
  OK has its own "Bill to" field (`Suggestion#makes_a_cost?`), prefilled from memory; what the row says wins, empty included. A `BankRule` that makes an expense can name the customer too (`billable_to`, on the rule's form and in the API as `billable_to_id`): a rule that applies itself flags the cost, and one that only suggests prefills the OK's field. A cost already flagged for a customer says so wherever its coding chips are drawn (`Reconciliation::Coding#billable_to`: the suggestion, the matched line) and in the Match list. Gross method: the cost stays an
  expense, the invoice line is revenue.

## Chart of accounts
- An account is written `account.label` ("200 Sales") in text and reports and `account.picker_label`
  ("200 — Sales (Revenue)") in a select (`AccountLabels`). `MoneyText.parse` reads an amount as typed
  ("1,300.50", "$40", "(25)"); `date_param(:from)` reads a date parameter in a controller.
- Accounts are `Plutus::Account` rows scoped by `tenant`; the app's additions are mixed in from
  `config/initializers/plutus_bank_accounts.rb` (`AccountArchiving`, the `bank_account` link).
  `AccountsController` lists the chart, adds an account by hand (type, name, code, description) and
  archives or restores one; bank accounts and cards are added under Banking. The page's search box
  is the contacts' one: the `search` Stimulus controller driving a Turbo frame, over a `matching`
  scope from the `Searchable` concern (`searchable_by :name, :code, :description`).
  An account's name opens its general ledger (`Reports::GeneralLedgersController`, in the sidebar
  under its own name), and a ledger row opens the document behind it (`entry_path_for`).
- Archiving (`archived_at`) hides an account from pickers and nothing else: postings, balances and
  reports keep it. Every picker query ends in `.active`; a line already on an archived account keeps
  it through an edit (`with_chosen_account`). `archive_blocker` names what still depends on an
  account (a bank account, a control account in Settings, a tax rate, a bank rule, a recurring
  invoice) and `archive!` refuses while anything does. Archiving a bank account archives its ledger
  account with it; the chart sends you to Banking for either direction.
- An expense account can name the income account its costs are billed as (`BillingIncome`,
  `billing_income_account`). `Billing::PickUp` reads it first, then
  `OrganizationSettings#billable_income_account`, then the cost's own account. It is set on the
  account's edit form (`AccountsController#edit`; type is never editable, a bank account's ledger
  side is edited under Banking) or for many at once from the chart (ticks on the expense rows,
  `Accounts::BillingIncomesController`). An income account others bill as can't be archived.
  Importers never touch it.
- Nothing new posts to an archived account: `RefusesArchivedAccount` on `LineItem` and `JournalLine`
  refuses a new line or a line moved onto one, and leaves existing lines alone. Importers
  (`Imports::BaseService` subclasses) run with `Current.importing` set and are let through.

- Find and recode is `Recoding` (a form object; `RecodingsController`, reached from the chart and
  the general ledger). It finds every `LineItem` and `JournalLine` on one account, on live
  documents, narrowed by dates, customer (`Document.for_customer`, or `without_customer` for
  "No customer yet"), vendor and kind (invoices only, or expenses and bills only). The GET page lists them with a tick each (`checklist` Stimulus
  controller); the POST applies to the ticked ones, all or nothing, either or both of: move to
  another account (each document reposts and gets a `reclassified` history line) and bill to a
  customer (the document's `billable_to`, a `billable_changed` history line; only expenses and
  bills, overwriting another customer, skipping costs already on an invoice). Control legs (bank,
  receivables, payables) are not lines and never move; bank rules and recurring invoices keep the
  account they name.

## Reports
- Every report is a `Reports::BaseReport` subclass (`app/services/reports/`) listed once in
  `Reports::Catalog` (key, title, class, the line on the Reports page). The catalogue drives the Reports
  index, `SavedReport::TYPES`, each page's heading and its address (`reports_<key>_path`). **A new report is
  a catalogue entry, a route and its class**; add a controller only to name it.
- `Reports::BaseController#show` builds the catalogue's class from the options, so a report that needs
  nothing else has an empty controller and no view (`reports/base/show`, by template inheritance). One that
  reports on something (an account, a contact, a category) defines `show` and calls `render_report`. Sibling
  reports share a parent controller (the two registers, the two activity reports, the budget reports).
- A page is `render "reports/page"` with what it adds (`lead`, `actions`, `notice`, `after`, `empty`,
  `toolbar: false`); that partial draws the heading, `reports/_toolbar` (the settings form, outside the
  frame) and `reports/_body` (header block, table, export, Save as; inside `dom_id(Current.organization,
  :report)`). `reports/_narrow`, `_account_picker` and `_category_picker` are the toolbar's extra fields.
- `Reports::Options` reads the query string (dates or a named `preset`, `compare_count`/`compare_unit`,
  `split`, `basis`, the show/hide flags, `tracking_option_ids`, `account_ids`, `contact_id`, and what some
  reports narrow by: `detail`, `status`, `source`, `age_by`, `days`, `budget_id`) and writes back
  the shortest query that reproduces it (`to_query`); nonsense falls back to defaults. A preset is carried
  by name, so it moves with the calendar. A point-in-time report (`self.as_of? = true`) opens with
  `defaults: { preset: nil }` and reads `as_of` or `to`.
- `Reports::Period` (presets, `previous`, `split`, labels) follows the financial year:
  `OrganizationSettings#financial_year_end_month`, Settings → Books. `Reports::Columns.build` turns options
  into columns: period columns, then variance (comparing with exactly one period), total (a split range
  only), YTD and percent, each derived column naming the columns it is `of`.
- Figures: `balances(period)` is one grouped query per period for every account, signed the way the
  account reads. With a tracking or contact filter it reads `Reports::LineSource` instead (posted document
  and journal lines; control legs are not lines). `cell(column) { |period| amount }` works out any column.
  A report says which toolbar settings it understands with `self.offers` and which sections it has with
  `self.sections`.
- `to_table` returns a `Reports::Table`: columns from `Table::Column.text`/`.link`/`.money`/`.percent`, rows
  from `Table::Row.section`/`.line`/`.subtotal`/`.total`/`.note`. The page (`reports/_table`), `Reports::CsvExport` and
  `Reports::PdfExport` (Prawn) all draw from it; every report answers `.csv` and `.pdf`. A money cell with
  an account and a period column links to the general ledger for those dates (`report_amount`).
- The profit and loss runs in sections: Income, Cost of goods sold (then Gross profit), Expenses
  (then Operating profit, when anything follows), Other income, Other expenses, Net income. An account's
  section is `Plutus::Account#report_section` (`AccountSections`): from `xero_type`, in either of Xero's
  spellings, else from its ledger type. The account edit form's "Profit and loss section" writes `xero_type`
  (`OTHER EXPENSE` is ours; Xero has no such type). `net_income` is still the check figure.
- Cash basis is computed, never posted. `Reports::CashBasisSource` (a `LineSource`) yields the lines money moved
  for: each payment's share of its invoice's or bill's lines (and their tax, on the tax account), dated the
  day it was paid; expenses and deposits as they are; journals unless `JournalEntry#cash_basis` is false (the
  tick on the journal form, Xero's `ShowOnCashBasisReports` on import). Shares are to the cent, the last
  piece taking the remainder, and cumulative, so a document paid in full has given each line exactly its
  amount. A report that offers `:basis` reads it when `options.cash?` (`cash_balances`); its heading says
  which basis, and cash figures don't link to the (accrual) general ledger. The balance sheet on cash takes
  the ledger, removes what invoices, bills and accrual-only journals posted, adds
  `CashBasisSource#settlement_balances`, and zeroes the control accounts into earnings. `documents:audit`
  lists journals cash basis will misread.
- Ledger reports: `Reports::GeneralLedger` is Account transactions (the address is still
  `/reports/general_ledger`): a block per account with opening balance, postings and closing balance; no
  account named means all of them, and `account_id=all` asks for that on the page. A posting's source is
  `Plutus::Entry#source_label` (`EntrySource`). A `Reports::Table::Row` may carry the `record` behind it, and
  the text column whose `source` is `:record` links to it (`entry_path_for`). `BaseReport#sides(period)` is
  debits and credits apart, `before(period)` everything earlier. On those sit `GeneralLedgerSummary`,
  `AccountSummary` (one account by month), `TrialBalance` (as at a date, or opening/movement/closing given
  a start), `EquitySummary`, `JournalReport` (entries with legs, `source:` narrows) and `LedgerExceptions`
  (rules and thresholds listed at the top of the class).
- Bank reports: `Reports::BankSummary` (opening, received, spent, closing per bank account),
  `Reports::BankReconciliation` (one account as at a date: books, outstanding payments and receipts, lines
  not yet reconciled, the statement balance expected and the difference; `detail` lists the lines) and
  `Reports::DuplicateStatementLines`. All read in the statement's sign.
  `Reconciliation::Summary.book_balance` and `.statement_balance(bank, as_of:)` are shared with the
  reconcile page's strip. A posting is outstanding when no statement line is matched to it (a payment's
  `bank_transaction`, a line's `document`) and it is dated on or after the account's first statement line.
- Cash flow: `Reports::CashSummary` reads every ledger entry touching a cash account (bank accounts that
  are not cards) and puts it on its other legs, a payment on the lines it paid
  (`CashBasisSource#by_payment`); `balanced?` checks opening + net = closing. `Reports::CashFlowStatement`
  rolls the same up by `activity_of(account)` (from `xero_type`). `Reports::CashProjection` (not a
  `BaseReport`; its own page with an inline SVG chart from `projection_chart`) lands outstanding invoices
  and bills on their due dates over 7, 30 or 60 days. A bill's `due_date` defaults to `Bill::TERMS` days
  after its date.
- Sales and purchases: both aging reports include `Reports::Aging` (entries as at the date, `detail`,
  `age_by`, bucket `days`). `Reports::DocumentRegister` lists invoices or bills (`kind`, `status`,
  `detail` for lines); `Reports::ContactActivity` (`side`) is opening, documents, payments and closing per
  contact; `ContactTransactions`, `IncomeExpenseByContact` (basis-aware) and `BillableExpensesOutstanding`
  complete the set. What a page is about (an account, a category, a bank account) travels as a plain id
  (`REPORT_SUBJECTS`, `SavedReport::SUBJECTS`); everything else is an option. A `Statement` (activity or outstanding) is
  built from those reports; `StatementPdf` draws it and `StatementMailer.send_statement(contact, ...)`
  emails it (it takes the contact and dates so it can be queued).
- Budgets: a `Budget` (optionally for one tracking option) has `BudgetLine`s, one per account and month
  (`month` is the first of the month; amounts read as the profit and loss shows them). `Budget#balances(period)`
  sums whole months. Reports → Budgets is the manager (`Reports::BudgetsController`): the edit page is a grid
  laid out by `Budgets::Grid`, saved all or nothing by `Budgets::SaveGrid` (a blank cell deletes), with the
  `budget-grid` Stimulus controller keeping totals live, filling a row to the right and showing one month at
  a time on a phone. `Imports::XeroBudgetService` reads Xero's Budget Manager export; `Budgets::CsvExport`
  writes the same layout. In a report a `Reports::BudgetPeriod` is a period read from the budget instead of
  the books: the profit and loss takes `budget_id` and shows a Budget column beside each period, and
  `Reports::BudgetSummary` and `Reports::BudgetVariance` are profit and loss subclasses. A report class says
  what it opens on with `self.defaults` (`Options` applies them until the setting is sent, even blank).
- A tracking filter value is an option id or `none:<category id>` (lines with no option of that category;
  the toolbar's "Not assigned").
- `bin/rails 'reports:seed_saved[/path/file.yml]'` (`Reports::SeedSaved`) creates or updates saved reports
  by name from a YAML list that names tracking by category and option and an account by code. The file is
  an installation's own, so it lives in the ops repo. `DRY_RUN=1` previews.
- `SavedReport` (Save as; Reports → Favourites and Custom): a name, a `report_type` from
  `SavedReport::TYPES`, the options as cleaned by `SavedReport.clean_options`, a star, and a `layout` that
  hides sections. Running one redirects to its report with `saved=<id>`; the page then takes its name and
  layout (`report_table` in `Reports::BaseController`). A new report type goes in `TYPES`.

## Books control
- The lock date (`OrganizationSettings#lock_date`, Settings → Books) closes everything dated on or before
  it. `LockDate` (on `Document` and `Payment`, each saying which date it goes by) refuses create, update and
  destroy, and `ensure_unlocked!` guards the steps that skip validation (void, unwind). `LockedLine` holds a
  document's `LineItem`s and `JournalLine`s. `Current.importing` is let through. `Recoding` skips locked
  documents (`Result#locked`); `Reconciliation::MatchDocument` and `Unmatch` refuse them. A document's type
  record is locked with it (`Document#changes_the_books?`). Bank rules set off by a statement import run
  outside `Current.importing`, so they answer to the lock and the history.
  Imports stay let through on purpose (a closed year can be loaded late); `closed_year_import_test.rb` holds that
  such a load changes nothing dated after the lock date. The history keeps contact details for good, also on purpose.
- `Auditable` writes the organisation's history as `AuditEvent` rows (who, subject, action, the fields that
  changed; a `secret:` field only as "changed"; nothing during an import). A model opts in with
  `audited organization:, label:, only:` (`also:` for changes kept on another row, a document's type record).
  `AuditEvent.record!` is the one way a line is written: it keeps who did it as `actor_label`, as they were
  named then. An import run writes one line for the run (`Imports::BaseService`), and emailing a statement
  writes one on the contact. `/history` (`HistoryController`) lists, filters and exports it;
  `/assurance` (`AssuranceController`) is the activity heatmap and the changes worth a second look. An event
  on a document keeps `settled`: whether it had a payment or a matched bank line at the time.
  `DocumentEvent` is still each document's own history.

## The API
- `/api/v1` is a JSON API for the books, built in the stages of `docs/API_PLAN.md`; the command-line tool
  on it (`pd`) lives in `partita_doppia_cli`, cloned beside this one. Conventional Rails: `namespace :api
  { namespace :v1 }` with plain `resources`, controllers under `Api::V1` inheriting `Api::V1::BaseController`
  (`ActionController::API`), Jbuilder views in `app/views/api/v1/`. **A new endpoint is a route above the
  catch-all, a controller and a Jbuilder partial**, reusing the scopes and services the pages use.
- Sign-in is a bearer token, never the browser's cookie. An `ApiToken` belongs to a user, is shown once
  (Settings → API tokens, `ApiTokensController`), kept as a SHA-256 digest, `read` or `write`, and revoked
  rather than deleted. `ApiToken.authenticate` refuses a token whose person couldn't sign in to the pages
  (`User#may_sign_in?`), and the hub refusing someone revokes their tokens. The base controller sets
  `Current.user`, `Current.organization` and `Current.api_token` from the token; a history line written
  during an API request says "via API token <name>".
- Anything but GET and HEAD needs a `write` token, by verb, so **nothing with an effect answers to GET**.
  Errors are `{ error: { code, message, fields } }`. One rate limit covers the whole API.
- A list is `paginate(scope)` (50 a page, 200 at most; `X-Total-Count` and a `Link` header with `next` and
  `prev`, filters kept), `updated_since(scope)`, `by_archived(scope)` and `choice(:name, allowed)` for a
  filter with set values. A parameter that can't be read is a 400 (`InvalidParameter`), never ignored. Money
  is `json_money(amount)`, a decimal string (`ApiHelper`). An index serves the partial; `show` may add what costs
  a query a record (an account's balance). Tests subclass `ApiTestCase` (`api_get`, `json`).
- Documents: `Api::V1::DocumentsController` is the parent of the six (`self.documentable_class`), with
  `SettleableDocumentsController` (invoices, bills: `status`, `number`) and `BankDocumentsController`
  (expenses, deposits: `bank_account_id`) between; all render `api/v1/documents/_document` by template
  inheritance. A list carries lines; `show` adds payments, history and attachment names. `status` filters
  in SQL (`Document.unpaid`, `paid_up`, `part_paid`, `nothing_paid`) and must agree with `Document#status`.
  A list preloads everything it prints (a test counts queries).
- Reports: `/api/v1/reports` is the catalogue (key, what it requires, the options it reads) and
  `/api/v1/reports/<key>` any report in it as its `Reports::Table` (`title`, `subtitle`, the `options` it ran
  with, `columns`, `rows` with `kind`, `cells`, `account_id` and `record`). `Reports::Builder` builds the
  report from the key and parameters; unlike the pages it never picks a default subject (a missing
  `account_id` is a 400), and dates or a preset that can't be read are refused. **A new catalogue report is
  served with no API change**, unless it is about something: then it goes in `Builder::SUBJECTS`. A saved
  report runs at `/api/v1/saved_reports/:id/report`. The cash projection has its own shape.
- Banking and control: `/bank_transactions` (statement lines; `document` and `payment_ids` say what each
  was matched to), `/reconciliation` (`Reconciliation::Summary#rows`), `/bank_rules`, `/recurring_invoices`,
  `/history` (the audit log, the page's filters) and `/organization` (settings a caller needs).
- The CLI builds its commands from one table (`RESOURCES` in `partita_doppia_cli`): **a new list endpoint
  here needs an entry there**, and its `SKILL.md` row.
- Writes: `create` answers 201 with the record and a `Location`, `update` (PATCH, only the fields sent)
  200, `destroy` 204. The body is `fields(:contact, *FIELDS)`: the record's fields bare or under its name,
  an unknown one refused (400), never dropped. A model's refusal is a 422 `invalid` with `fields`
  (`render_invalid`; `RecordInvalid` and `RecordNotDestroyed` are rescued, so use the bang methods). What
  the pages archive rather than delete takes `archived: true/false` in an update (`archive_or_restore`).
  Tests use `api_post`/`api_patch`/`api_delete` (a write token) and `assert_refused`.
- Document writes: the body mirrors what is read (`lines`, the type's fields flat). A subclass names
  `type_fields`, `document_fields` and `line_fields`, and `prepare`s a new document (control account, usual
  bank account). Invoices and bills are drafts unless `approve: true`; `POST .../approve` and `.../void` are
  the state changes, `DELETE` removes what nothing is settled against. `lines` on an update are the lines
  from then on (`replacing`). The model's own methods do the work (`update_and_repost!`, `approve!`,
  `void!`), so the lock date, archived accounts and history hold. `own_tracking!` refuses another
  organization's tracking options, which the model would take.
- A POST with an `Idempotency-Key` is done once (`answer_once`, `ApiIdempotencyKey`, kept a day, swept
  nightly): the same request gets the first answer back, a different one under the same key is refused.
  A document's own history names the token (`DocumentEvent#actor_name`).
- Banking writes: `POST /bank_statements` takes a file's text (`content`, read by `Imports::StatementUpload`,
  which the import page uses too) or `lines`. A statement line is reconciled by `POST
  /bank_transactions/:id/match|allocate|categorize|transfer|ignore|unmatch`, each calling the
  `Reconciliation::` service the reconcile page calls and answering the line as it now stands; a
  `Mismatch` is a 422. Bank rules are written like any record (`conditions` replace) and run with `POST
  /bank_rules/apply`. Ids a coding names are looked up in the organization first (`owned!`, `own_tracking!`).
- The rest of the writes: recurring invoices (`POST .../run` makes the invoice now), budgets (`lines`
  set the figures they name through `Budgets::SaveGrid`, a null amount clears one), `POST
  /invoices/:id/send_email|mark_sent|mark_unsent`, `POST /statements` (emails one), and find and recode
  (`GET /recodings` finds lines and their keys, `POST /recodings` applies to the `line_keys` named).
  Anything that sends email is `slows_sending` (30 an hour a token). Share links are not in the API.
- Suggestions: `GET /bank_transactions/:id/suggestions` is the reconcile page's ranked list
  (`Reconciliation::Suggester`) with the coding each would make, and every waiting line in a list carries
  its best as `suggestion`. `POST .../accept_suggestion` (`kind`, `target_id`, `billable_to`) takes only a
  suggestion the line has now and that is confident; `Reconciliation::AcceptSuggestion` is what both it and
  the page's OK call. **Only a person teaches `Reconciliation::Memory`**: `Document.untouched_by_api`
  reads a document's history for lines written under a token. A payee is learnt from a reconciled line
  only when no token touched its document; a document is learnt from by its contact's name unless a token
  made or recoded it. An edit's history now carries `Accounts` and `Tracking`, which is how a token's
  recoding is seen. A statement sent again never renames the payee of a line already reconciled.
- What the review of the writes changed, and must stay: a voided document takes no payment and no
  statement line (`Payment`, `MatchDocument`); every amount is under `MoneyText::CEILING`; `fields` checks
  shape as well as names (`well_formed!`: one value a field, lists only where declared, a real date in
  anything named like one, at most `MAX_ROWS` nested records); an `Idempotency-Key` is claimed before the
  work and freed if it fails; email is capped by person and at `MAX_RECIPIENTS`; bank rules, tax rates,
  tracking categories, budgets, recurring invoices and a statement line set aside are `audited`.
  `test/controllers/api/v1/write_hardening_test.rb`.
- Hostile input is a 400, never a 500: every query parameter takes one value unless it is in
  `LIST_PARAMS` (`one_value_each`), `page` has a ceiling, and a report is refused over `MAX_YEARS` or
  `MAX_SPLIT` columns (`ReportsController#affordable!`). `test/controllers/api/v1/hostile_input_test.rb`.
- Never in a response: a token or its digest, the bank feed access URL, sign-in codes.

## Share links
- An approved invoice can carry one public link (`DocumentShare`, `has_one :share` through the
  `Shareable` concern on `Document`): the record being there is what "shared" means. The token is
  encrypted (deterministic, so it can be looked up) and shown on the invoice page. `start_sharing!`,
  `roll_share!` (new token, new year) and `stop_sharing!` each write a history line; voiding or
  unapproving ends the link for good. Links are made by hand only: emailing an invoice makes none.
- A link lasts `DocumentShare::LIFETIME` (one year) from the day it was made, with no extending;
  expiry is checked on every lookup and `DocumentShare.sweep_expired` runs nightly (`config/recurring.yml`).
- `/i/:token` (`Public::InvoicesController`, layout `public`) serves the live invoice and its PDF
  without sign-in, finds it by token alone (`DocumentShare.shared_invoice`), and answers every link
  that doesn't work with the same 404. The public layout loads no scripts and nothing from another
  site; keep it that way. The token is struck from the request log
  (`config/initializers/filter_share_tokens_from_log.rb`). `Invoices::SharesController` is the
  signed-in side; `invoices/_share` is the section on the invoice page, and `invoices/_paper` is the
  invoice markup the print page and the public page share.
- In the app the section also has Share: the `share-link` bridge component hands the address to the
  native share sheet. It is its own component, so the button shows only in a build that registers it.

## The iOS app (Hotwire Native)
- Lives in `partita_doppia_ios`, cloned beside this one. Inside the app (`hotwire_native_app?`,
  turbo-rails' user-agent check) the layout drops its own chrome, serves `viewport-fit=auto`, and
  hides what a native component draws (`[data-bridge-components~=…]` rules in the stylesheet).
  `/configurations/ios_v1.json` (`NativePathConfiguration`) names modal paths and native screens;
  keep it in step with the app's bundled `path-configuration.json`. `/menu` is the app's More
  tab. Bridge Stimulus controllers live in `app/javascript/controllers/bridge/` (`form`, `button`,
  `menu`, `share`, `share_link`, `theme`) on `@hotwired/hotwire-native-bridge`, vendored under `vendor/javascript`.
  Every page has a `page_title` (the app's navigation bar shows it). `DEV_LOGIN_CODE` pins the
  sign-in code in development only, for driving the app in a simulator.

## Tracking categories (Xero-style)
- `TrackingCategory` → `TrackingOption`; anything `Trackable` (`LineItem`, `JournalLine`,
  `BankRule`) holds one `TrackingSelection` per category. At most two categories are active,
  like Xero. Forms and importers assign `tracking_option_ids`; the last option per category wins.
- Under a form's line items sits one pick per category, "<Category> on every line…" (`shared/_line_items_fields`, `line-items#trackAll`): it sets that category on every row there, "None" clears it, and it is never sent.
- Xero exports carry `TrackingName1/TrackingOption1` (and 2) per line; `Imports::TrackingResolver`
  creates categories and options on first sight. `Reports::ProfitAndLossByTracking` is the profit and loss
  with a column an option (an `OptionPeriod` each; lines read once and dealt out), so it has sections,
  basis and a filter by the other category, and shows the plain P&L's net income as a check figure.
  `Reports::TrackingSummary` rolls it up to income, expenses and net per option.

## Xero API connection
- Settings → Xero connects over OAuth 2.0 (`Xero::Client`, tokens encrypted on `XeroConnection`); app
  client id and secret live in credentials as `xero.client_id` / `xero.client_secret`. `Xero::Pull`
  turns each API collection into the CSV the file importers already read, so `Xero::Import` (run by
  `XeroImportJob`, progress on the connection) is the bundle import fed from the API: chart, tax rates,
  contacts, tracking categories, sales invoices and bills with lines, tracking and payments, spend and
  receive money (`Imports::XeroBankTransactionsService` → Expense/Deposit), transfers
  (`Imports::XeroBankTransfersService`), and manual journals. Scopes are the granular read set; apps
  Xero registered after March 2026 can't read the ledger journals, so conversion balances are entered by
  hand. Tests use `FakeXero` (test/support) with fixtures in `test/fixtures/files/xero_api`.

## Xero migration toolkit (rake)
- `bin/rails 'xero:import[/path/to/bundle]'`, `xero:status`, `xero:reset` (keeps the chart),
  `'xero:reset[everything]'`. `DRY_RUN=1` previews any of them; production reset needs
  `CONFIRM=<org name>`. Joel's deployment notes and the script that runs these tasks on his
  server live in the private companion repo `partita_doppia-ops`, cloned beside this one; this
  repo is public, so nothing about any one installation is written into it.

## Run locally
- `bin/dev` boots the Launchpad SSO hub (`../launchpad`, port 3000) and this app (port 3001)
  together via `Procfile.dev`. Open **http://accounting.lvh.me:3001** — the SSO cookie is scoped
  to `.lvh.me`, so `localhost` never signs in (a dev-only middleware redirects it for you).
- Override the hub checkout with `LAUNCHPAD_DIR=/path bin/dev`.

## Backlog
Open work lives in `BACKLOG.md`. Add to it rather than to this file.

## Deferred until actually needed
- Multi-tenant membership/roles/switching (single-tenant now; structure is ready).
- Stripe billing (add when the app monetizes).

## Build the domain on top
Add domain models/controllers/views. The foundation (auth, tenancy, mail) is done.

## Run CI locally before pushing

To avoid failing on GitHub Actions, get this repo's CI green locally first. Work in this order; stop and show any change that isn't purely mechanical.

1. **Lint** (`rubocop-rails-omakase`) — `bin/rubocop`. If it reports offenses, run the SAFE autocorrect only: `bin/rubocop -a` (never `-A` / unsafe). These are style-only (single vs double quotes, array-bracket spacing, trailing whitespace, final newlines); confirm `bin/rubocop` then reports zero offenses. No logic changes.
2. **Tests** — `bin/rails db:test:prepare test`. Two recurring failures have test-env-only fixes (never touch production paths):
   - *"Missing Active Record encryption credential: primary_key"* → add dummy AR encryption keys in `config/environments/test.rb` (real keys still come from credentials/ENV when present).
   - *"Google API error: request denied" / geocoding failures* → route Geocoder through its built-in `:test` lookup in the test environment so no real Google call is made.
   - A genuine missing-coverage gap or real code bug gets fixed here, not papered over.
3. **Security / deps** — `bundle exec bundler-audit check --update` (fix real CVEs by bumping the gem, don't hand-edit the lockfile to hide a vuln), `bin/brakeman --no-pager` (triage low-confidence pre-existing warnings, don't blindly silence), `bin/importmap audit`.
4. **System tests** (only if asked) — `bin/rails test:system` is browser-based and app-specific (e.g. a location picker not populating in headless mode). Report as a separate known-red item; don't chase unless asked.

Rules: one small commit per concern (lint separate from test-config separate from deps). The bar is: lint clean, unit + integration tests green with NO real secrets required, deps audited.
