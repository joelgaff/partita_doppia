# Ideas from Freshbos

Freshbos (<https://github.com/wesbos/freshbos>) is a self-hosted FreshBooks
replacement: TypeScript on Cloudflare Workers, MIT licence. Its README, feature
docs and file list were read on 17 December 2026 for things worth having here.
The source was not read, and nothing ports as code: these are ideas only.

Nothing below is started. Each item wants its own plan (tests first, a pull
request each) when it is picked up.

## Do first

In this order.

1. **Recurring expenses.** An expense on a schedule (hosting, rent, a
   subscription). Freshbos pauses one, with the reason shown, when it can't be
   created, and catches up on missed dates (up to 24 at a time). We have
   recurring invoices only; most of the scheduling can be reused. Smallest of
   the three and used every month.
2. **Receipts by email, then receipt scanning.** Forward a receipt to one
   address and each attachment becomes a draft expense marked for review.
   Freshbos accepts mail only from a team member, only when it passes DMARC,
   and processes each message (by `Message-ID`) once; it caps message and
   attachment sizes. Scanning then reads merchant, date, total, tax and
   currency from a photo or PDF and prefills the expense to be checked. We have
   attachments on documents and no inbox. Build the inbox first: it is useful
   without scanning. Open: how mail reaches the app (MailerSend inbound, or
   Action Mailbox), and which model reads a receipt.
3. **An MCP server on the API.** `/api/mcp` with OAuth sign-in, so Claude on
   the web and on a phone can use the books with no token to copy. A read-only
   connection hides the write tools as well as refusing them. We have the API,
   `pd` and tokens, so this is a layer over what exists; it would let the books
   be used from a phone, not only through the agent on the Beelink. Needs a
   security review before merging: it is a new way in.

## Small, any time

- **Period placeholders in recurring invoices.** `::month::`, `::year::`,
  `::day::` and offsets (`::month+1::`) in a line description, filled from each
  invoice's issue date: "Hosting for ::month:: ::year::" becomes "Hosting for
  January 2027". Ours are fixed text.
- **Recurring invoice safeguards.** Freshbos records each template and date
  before anything is made, so a retry never bills twice, and after missed dates
  creates every invoice but emails only the latest. Check ours against both
  rules; this has not been checked.
- **Token expiry.** A token can be given a life in days. Already in
  `BACKLOG.md`.
- **Try a rule before trusting it.** Freshbos's "Test on your data" replays
  expenses already coded by hand and shows how often its model agrees, changing
  nothing. The same would work for a bank rule or `Reconciliation::Memory`:
  show what it would have done to lines already reconciled.
- **Backup and restore commands.** One command exports the database and files,
  another restores them. First find out what Hatchbox already keeps.

## Later, if wanted

- **A model as a last resort for coding.** Rules and memory first; only what
  they leave uncoded goes to a model that picks one of the organisation's own
  accounts. At or above a threshold (85% there) it applies; below, it waits for
  review; every accepted answer becomes a rule, so a payee is asked about once.
  Off until switched on, since it sends lines to a provider. It would help only
  with payees seen for the first time.

## Bigger, only if the business needs them

- **Online payment.** Stripe Checkout from the public invoice link, the payment
  recorded when Stripe confirms. Freshbos also saves a card to charge recurring
  invoices. Our share link shows the invoice and takes no money. See "Fee-net
  payments" in `BACKLOG.md`: processor fees would need handling.
- **Client portal.** A client signs in by an emailed link, sees all their
  documents and pays several at once.
- **Estimates.** A quote a client accepts from a link, then turned into an
  invoice. We have no model for quotes.
- **Payment reminders and late fees.** Freshbos has reminder settings; how they
  work was not read.
- **Viewed tracking and comments** on the public invoice page.
- **Time tracking and projects.** A timer, unbilled time on the dashboard, time
  billed onto invoices.

## Not worth it

- **Its accounting core.** Freshbos calls its own "basic accounting"; ours
  (double entry, cash basis, tracking, budgets, the lock date, the history) is
  well ahead.
- **Bank feeds.** It uses Plaid and SimpleFIN; we have SimpleFIN.
- **Two-factor sign-in.** The hub owns sign-in here.
- **The FreshBooks importer and the Cloudflare deployment.** Particular to its
  stack and its users.
