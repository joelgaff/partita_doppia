# The API

A JSON API for the books, so a script or an agent can do what a person does in
the pages. Read-only first, writes after. A command-line tool, `pd`, is built on
it and is how an agent is expected to work with the application.

Xero's Accounting API was read for one thing: the list of things an accounting
API lets a caller do. Nothing else is taken from it. This is a conventional
Rails API.

## Decided

- **Addresses.** `namespace :api { namespace :v1 }` and plain `resources`:
  `/api/v1/invoices`, `/api/v1/contacts/:id`. Plural, snake_case, the standard
  seven actions and HTTP verbs, standard status codes.
- **Names follow the application.** `organization`, `invoices`, `bills`,
  `expenses`, `deposits`, `transfers`, `journal_entries`, as the models and the
  pages already have them.
- **Controllers.** `Api::V1::BaseController < ActionController::API` (no cookies,
  no CSRF, no layout), with token sign-in, `Current.organization`, JSON errors
  and paging. Each resource controller reuses the models, scopes and services
  the pages use. Nothing about the books is written twice.
- **JSON is Jbuilder**, already in the Gemfile: `app/views/api/v1/<resource>/`
  with a `_<resource>.json.jbuilder` partial shared by `index` and `show`.
- **Sign-in is a bearer token** (`authenticate_with_http_token`). An `ApiToken`
  belongs to a user, is shown once, stored as a digest, can be revoked, records
  when it was last used, and carries a scope: `read` now, `write` later. Tokens
  are made and revoked under Settings; both write a history line. Requests are
  rate limited (`rate_limit`).
- **One organization per token.** No tenant header.
- **Lists come a page at a time**, as Basecamp's API does it: a `Link` header
  carries the address of the next page and `X-Total-Count` the number of records.
  A caller follows the link until there is none. Lists also take `updated_since`,
  `from`, `to`, `status`, `contact_id` and `q` where they mean something.
- **Values.** Money is a decimal string, dates are ISO 8601, ids are the
  application's own.
- **Errors** have one shape: `{ "error": { "code", "message", "fields" } }`,
  with 401, 403, 404, 422 and 429 used as Rails uses them.
- **The CLI is its own repository**, `partita_doppia_cli`, cloned beside this
  one like the iOS app: a Ruby gem on Thor, installed as `pd`. It reads a base
  address and a token from its own config file, prints a table or `--json`, and
  has `pd describe`, which lists every resource and option. Its repository
  carries a README for people and a skill file for agents (when to use `pd`,
  the common commands), as 37signals' own command-line tools do.
- **A token is `read` or `write`**, nothing finer.
- **No dry run.** A write either happens or is refused with the reason.
- **Never in the API:** the bank feed access URL, tokens of any kind, sign-in
  codes.

## Stages

Each stage is a pull request, tests first, and ends with the CLI able to do what
the stage added.

### Read

1. **Tokens and the skeleton.** *(built)* `ApiToken`, the Settings page for them, the base
   controller, `GET /api/v1/organization` and `/api/v1/me`. A security review
   before merging: this is a new way in.
2. **Reference data.** *(built)* Accounts, contacts, tax rates, tracking categories and
   options, bank accounts.
3. **Documents.** *(built)* Invoices, bills, expenses, deposits, transfers, journal
   entries, each with its lines, tracking, payments and history; `/payments`.
4. **Reports.** *(built)* Every report in `Reports::Catalog` at `/api/v1/reports/<key>`,
   taking the options the page takes. One controller: every report already
   builds a `Reports::Table`. Budgets and saved reports.
5. **Banking and control.** *(built)* Statement lines with their match state, the
   reconciliation summary, bank rules, the history, the lock date and settings.
6. **The CLI, complete for reads.** *(built)* `pd invoices list --status overdue`,
   `pd reports profit_and_loss --preset last_quarter`, `pd describe`.

### Write

7. **Contacts and reference data.** *(built)* The first use of the `write` scope.
8. **Documents.** *(built)* Create, update, approve, void, delete; payments. Drafts, the
   lock date and archived accounts hold as they do in the pages. Every change is
   in the history under the token's user, marked as made through the API. An
   `Idempotency-Key` header makes a repeated request safe.
9. **Banking.** *(built)* Upload a statement, match, allocate, create from a line,
   unmatch, run rules.
10. **The rest.** *(built, but for share links: their token is never served, so they stay in the pages)* Budgets, recoding, recurring invoices, sending an invoice or a
    statement, share links.
11. **Reconcile suggestions.** *(built)* What the reconcile page would suggest for a
    statement line (a rule, a matching document or transfer, what the books
    remember about the payee), each with the coding it would make; the best one
    on every waiting line in the list. A confident suggestion can be accepted,
    which is the page's OK; anything less sure is the caller's own judgement and
    goes through match or categorize. Only a person teaches the memory: a
    document a token made, changed or matched is left out of it.

## Left out

- Webhooks, OAuth for third parties, switching between organizations.
- Sign-in, People, and the Xero and bank feed connections: browser only.
- Payroll, purchase orders, quotes, credit notes: the application has no model
  for them.

## Open

- How the CLI is installed on the machines that use it. Today: clone it and
  `bundle exec rake install`. A published gem would be one `gem install`.
