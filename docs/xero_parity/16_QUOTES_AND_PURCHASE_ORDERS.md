# 16 — Quotes and purchase orders (later)

Recorded so the shape isn't lost. This organisation has one quote ever and no purchase orders,
so build this only when one is needed. Plan 08 (items) first.

## What Xero has

- **Quotes** (Sales → Quotes): tabs All, Draft, Sent, Declined, Accepted, Invoiced. Columns:
  number (`QU-0001`), reference, contact, issue date, expiry date, status, total. A quote has a
  title, summary, lines (like an invoice), and terms. It's sent by email with an online view where
  the customer can **accept or decline** (with a comment). An accepted quote becomes an invoice in
  one click ("Copy to invoice"), and the quote goes to Invoiced.
- **Purchase orders** (Purchases → Purchase orders): tabs All, Draft, Awaiting approval,
  Approved, Billed. Number (`PO-0001`), supplier, delivery date and address, lines. Sent to the
  supplier, then "Copy to bill" when the bill arrives.
- Neither posts to the ledger.

## Design

- Not `Document`s: they don't post, and `Document` is "every ledger transaction". Instead, a
  separate `Estimate` model, with a delegated type `Quote` / `PurchaseOrder` if both are built,
  sharing line items (`LineItem` is polymorphic via `lineable`, so it fits).
- Numbering: `OrganizationSettings` gains `quote_prefix`/`quote_next_number` (and PO), the way
  `next_invoice_number` works.
- Quote acceptance by the customer: reuse the share-link pattern (`Shareable` with a token,
  `/q/:token`, the public layout with no scripts). Accept and Decline are plain form posts,
  so no JS is needed. Each writes a history line.
- "Copy to invoice" / "Copy to bill" builds a new draft invoice or bill from the lines (the
  existing invoice `copy` action shows the pattern), and links back.
- Import: the one historical quote is kept as a PDF (README checklist), not imported.

## Prompt

> Build plan 16 in `docs/xero_parity/16_QUOTES_AND_PURCHASE_ORDERS.md`, quotes only: a
> non-posting `Quote` with lines and its own number sequence, email with a token link where the
> customer accepts or declines, and Copy to invoice. Tests first.
