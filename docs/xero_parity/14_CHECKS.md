# 14 — Checks

Xero's Purchases → Checks: a few checks are written each year. Small, with no dependencies.

## What Xero has

- **Checks** list: check number, payee, date, memo, bank account, status (Reconciled, etc.),
  amount. Buttons: Spend Money (a check is a spend-money transaction with a check number),
  Print, Edit Check Styles.
- Writing a check: a payee, bank account, date, check number (next in sequence for that bank
  account, editable), lines like spend money, memo. Paying a bill by check works the same way
  from the bill.
- **Print**: onto check stock, using a chosen check style (layout and offsets for top-, middle-
  or bottom-check stock), with the amount in words.
- Matching on the reconcile screen by check number (bank lines usually carry "CHECK 1234").

## What we have

`Expense` (spend money, from a bank account) and `Payment` (on a bill), each with a free-text
`reference`. Reconcile matching uses amount, date and payee.

## Design

- `Expense` and `Payment` get `check_number` (integer, nullable), unique per bank account among
  live records. `BankAccount#next_check_number` is the highest used + 1, editable in Banking.
- A **Write check** action under Purchases (a new `Expense` with a check number) and a "Pay by
  check" option on a bill's payment form.
- `ChecksController#index`: expenses and payments with a check number, filterable by bank
  account and by whether each is reconciled.
- Printing: a print view (`checks/:id/print`) laid out for standard US voucher check stock
  (check on top, two stubs), with the amount in words (`AmountInWords`, a small PORO with tests),
  payee, date and memo, plus offsets in `OrganizationSettings` for alignment. HTML print first.
  Add a PDF only if the HTML print can't be aligned.
- Reconcile: `Reconciliation::Suggester` ranks an open check whose number appears in the bank
  line's description (`/CHECK\s*#?\s*(\d+)/i`) above amount matches.
- Import: Xero's spend-money export carries the check number in Reference. Set `check_number`
  when the reference is all digits and the payment came from a bank account (not a card), and
  test it with a fixture.

## Tests first

1. `AmountInWords`: 0.05, 1,234.56, 1,000,000.00, and the "and xx/100" form.
2. Check number uniqueness per bank account. The next number is suggested.
3. The Suggester ranks a bank line "CHECK 1043" against open check 1043 first.
4. The import sets the check number from a numeric reference.

## Prompt

> Build plan 14 in `docs/xero_parity/14_CHECKS.md`: check numbers on expenses and bill payments
> with a per-bank-account sequence, a Checks list, a printable check (amount in words), check
> number matching in the reconcile suggester, and check numbers from imported references.
> Tests first.
