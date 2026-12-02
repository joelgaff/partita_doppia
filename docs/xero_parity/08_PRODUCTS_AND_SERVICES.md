# 08 — Products and services

Xero's item catalogue ("Products and services"), used heavily in this organisation: a long list
of coded items with sale prices that fill invoice lines. Plus the Sales by Item report.

## What Xero has

- **Sales → Products and services**: a list with Code, Name, Cost price, Sale price, Quantity
  (tracked items only), and an Add filter / Status (Active, Archived) / search. Buttons: New item,
  Import, Export.
- An **item**: Code (unique, up to 30 chars), Name, "I purchase this item" (purchase description,
  cost price, purchase account, tax rate) and "I sell this item" (sales description, sale price,
  sales account, tax rate). A tracked-inventory option, which this organisation doesn't use.
- On an invoice or bill line, an **Item** column: picking one fills the description, unit price,
  account and tax rate for that side. Everything stays editable on the line, and the line keeps
  the item code.
- **Sales By Item** report: per item, quantity sold, total sales, average price, for a
  period, from invoice lines carrying the item.
- Xero's item export columns are the import format: `*ItemCode, ItemName, Quantity,
  PurchasesDescription, PurchasesUnitPrice, PurchasesAccount, PurchasesTaxRate,
  SalesDescription, SalesUnitPrice, SalesAccount, SalesTaxRate, InventoryAssetAccount,
  CostOfGoodsSoldAccount, Status`. Check this against the real export before writing the
  fixture.
- Invoice and bill CSV exports carry `InventoryItemCode` per line.

## What we have

No items. `LineItem` has account, tax rate, description, quantity, unit amount, tracking,
`rebills`. The invoice form's line rows are driven by the `line-items` Stimulus controller.
The invoice and bill importers ignore `InventoryItemCode`.

## Design

- `Item` (organisation, `code` unique per organisation, `name`, `sales_description`,
  `sales_unit_price`, `sales_account_id`, `sales_tax_rate_id`, `purchase_description`,
  `purchase_unit_price`, `purchase_account_id`, `purchase_tax_rate_id`, `archived_at`).
  `Searchable` (`searchable_by :code, :name, :sales_description`). Archiving works like
  accounts': it hides an item from pickers and nothing else.
- `LineItem` gets `item_id` (nullable). A line keeps its item for reporting, even after its
  description and price have been edited.
- `ItemsController` (index with search via the `search` Stimulus controller and Turbo frame,
  new, create, edit, update, archive/restore) under Sales, in the sidebar beside Contacts.
- **On the line form**: an item picker (a `<select>`, or a small autocomplete if the list is
  long; reuse `search`). On change, the `line-items` controller fills description, unit price,
  account and tax from `data-` attributes on the chosen option (sales side on invoices, purchase
  side on bills and expenses) and recalculates the totals. No round trip.
- **Archived account on an item**: the picker skips items whose account is archived, and the
  item page says why (`RefusesArchivedAccount` would refuse the line anyway).
- **Import**: `Imports::XeroItemsService` (an `Imports::BaseService`) for the Xero items CSV:
  header normalisation as usual, accounts matched by code, tax rates by name. Add it to the
  bundle import (`items.csv`) and, for the API pull, `Xero::Pull` gets `/Items`, with a FakeXero
  fixture.
- **Invoice/bill importers**: set `line_item.item` from `InventoryItemCode` when the item exists.
  Importing items before invoices in the bundle order makes that work.
- **Sales by Item**: `Reports::SalesByItem`, from posted invoice lines with an item: quantity,
  net amount, average unit price per item. A "No item" row for the rest. Plan 01 filters
  (tracking, contact). Accrual by invoice date. On cash basis, use the plan 03 allocation.

## Tests first

1. `ItemTest`: code unique per organisation, archived scope, search.
2. `Imports::XeroItemsServiceTest` against `test/fixtures/files/xero/items.csv` (made-up items,
   real header layout): creates, updates on re-import, reports unknown accounts.
3. Invoice importer: a line with a known `InventoryItemCode` gets its item.
4. A system test: on a new invoice, picking an item fills the line, and the totals update.
5. `Reports::SalesByItemTest`: quantities and totals per item. Drafts excluded. "No item" row.

## Prompt

> Build plan 08 in `docs/xero_parity/08_PRODUCTS_AND_SERVICES.md`: an `Item` catalogue (sales and
> purchase sides, archive), an item picker on invoice/bill/expense lines that fills the line via
> the `line-items` Stimulus controller, an importer for Xero's items CSV (bundle and API), item
> codes on imported invoice lines, and a Sales by Item report. Tests first.
