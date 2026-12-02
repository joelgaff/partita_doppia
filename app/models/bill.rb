# Something received that still has to be paid: accrued to a payable
# (liability) account and settled later by a payment.
class Bill < ApplicationRecord
  include PurchaseDocument

  belongs_to :payable_account, class_name: "Plutus::Liability"

  scoped_to_organization :payable_account, organization: ->(b) { b.document&.organization }

  TERMS = 30   # days a bill has to be paid when it names no due date
  before_validation { self.due_date ||= document.date + TERMS if document&.date }

  def settleable? = true
  def control_account    = payable_account
  def control_account_id = payable_account_id
  def draftable?  = true
  def copyable?   = true

  # The vendor and the payment terms: the gap between the bill's date and when it is due.
  def copy_from(source, original:, document:)
    self.vendor   = source.vendor
    self.due_date = document.date + (source.due_date - original.date).to_i if source.due_date && document.date
  end

  def take_control_account_from(settings)
    self.payable_account = settings.payable_account if settings.payable_account
  end

  def status
    return "paid"    if document.paid?
    return "partial" if document.paid_amount.positive?
    "open"
  end

  def ledger_legs(document)
    { debits: purchase_debits(document), credits: [ { account: payable_account, amount: document.total } ] }
  end

  def ledger_description(document) = "Bill: #{document.counterparty} — #{first_category_name(document)}"

  # Money out against the accrual: the liability comes down, the bank goes down.
  def settlement_legs(bank_account) = [ payable_account, bank_account.account ]
  def settlement_direction          = :made
end
