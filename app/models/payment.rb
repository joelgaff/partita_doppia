# A settlement against a document that can take one (invoice or bill). The
# type says which accounts move; the payment only knows the bank and the amount.
class Payment < ApplicationRecord
  belongs_to :organization
  belongs_to :document
  belongs_to :bank_account
  belongs_to :bank_transaction, optional: true        # the statement line this settled, if any
  has_many   :entries, class_name: "Plutus::Entry", as: :commercial_document
  include LockDate
  include Auditable
  audited organization: ->(p) { p.organization }, label: ->(p) { "Payment · #{p.document.label}" }, only: %w[amount paid_on bank_account_id]

  def lock_dated_on     = paid_on
  def lock_dated_on_was = paid_on_in_database

  validates :amount, numericality: { greater_than: 0, less_than: MoneyText::CEILING }
  validates :paid_on, presence: true
  validate  :document_takes_payments
  validate  :document_belongs_to_org
  scoped_to_organization :bank_account, organization: ->(p) { p.organization }
  validate :amount_within_balance_due, on: :create

  after_create :post_to_ledger
  after_create :record_history

  def direction = document.documentable.settlement_direction
  def label     = "Payment ##{id}"

  # Remove this payment as if it never happened: its posting goes, any
  # statement line it settled returns to the queue, then the row itself.
  # record: false when the caller writes its own history line (a void does).
  def unwind!(record: true)
    ensure_unlocked!
    transaction do
      line = bank_transaction
      Ledger.reset_for(self)
      destroy!
      line&.refresh_status!
      document.record_event!(:payment_removed, **history_details) if record && !document.destroyed?
    end
  end

  private

  def document_takes_payments
    return if document.nil?
    errors.add(:document, "is a draft; approve it first") if document.draft?
    errors.add(:document, "is voided") if document.voided?
    return if document.settleable?
    errors.add(:document, "cannot take payments")
  end

  def document_belongs_to_org
    return if document.nil? || document.organization_id == organization_id
    errors.add(:document, "must belong to this organization")
  end

  def amount_within_balance_due
    return if document.nil? || amount.nil?
    already = document.payments.sum(:amount)
    if already + amount > document.total
      errors.add(:amount, "exceeds balance due ($#{'%.2f' % (document.total - already)})")
    end
  end

  def record_history = document.record_event!(:payment_recorded, **history_details)

  def history_details
    { amount: amount, bank_account: bank_account.name, paid_on: paid_on.iso8601, direction: direction,
      via: bank_transaction_id ? "reconcile" : "manual" }
  end

  def post_to_ledger
    debit, credit = document.documentable.settlement_legs(bank_account)
    Ledger.post(
      description: "Payment #{direction == :received ? 'received' : 'made'}: #{document.label} — #{document.counterparty}",
      date: paid_on,
      commercial_document: self,
      debits:  [ { account: debit,  amount: amount } ],
      credits: [ { account: credit, amount: amount } ]
    )
  end
end
