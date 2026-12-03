class RecurringInvoice < ApplicationRecord
  FREQUENCIES = %w[weekly monthly yearly].freeze

  include Auditable
  audited organization: ->(r) { r.organization }, label: ->(r) { "Recurring invoice · #{r.client_name}" },
          only: %w[client_name contact_id frequency interval next_run_on end_on active email_on_generate approve_on_generate]

  belongs_to :organization
  belongs_to :contact,            optional: true
  belongs_to :receivable_account, class_name: "Plutus::Asset"
  has_many   :line_items, -> { ordered }, as: :lineable, dependent: :destroy, inverse_of: :lineable
  accepts_nested_attributes_for :line_items, allow_destroy: true, reject_if: :all_blank

  before_validation :sync_client_name_from_contact
  validates :client_name, :frequency, :next_run_on, presence: true
  scoped_to_organization :contact, :receivable_account, organization: ->(r) { r.organization }
  validates :frequency, inclusion: { in: FREQUENCIES }
  validates :interval,  numericality: { greater_than: 0 }
  validates :net_days,  numericality: { greater_than_or_equal_to: 0 }

  scope :due, ->(as_of = Date.current) { active.where("next_run_on <= ?", as_of).where("end_on IS NULL OR end_on >= ?", as_of) }
  scope :active, -> { where(active: true) }

  def customer_display = contact&.name.presence || client_name

  # What each run will invoice, tax included.
  def amount = line_items.sum { |item| item.gross }

  # The dates it will run on up to a date, while it is active and before it ends.
  def runs_until(date)
    return [] unless active?
    runs = []
    run  = next_run_on
    while run <= date && (end_on.nil? || run <= end_on)
      runs << run
      run = advance(run)
    end
    runs
  end

  # Materialize one real Invoice for the current period and advance the schedule.
  def generate!(as_of: Date.current)
    ActiveRecord::Base.transaction do
      invoice = organization.documents.build(
        contact:      contact,
        date:         as_of,
        reference:    "Recurring ##{id}",
        state:        approve_on_generate? ? "approved" : "draft",
        documentable: Invoice.new(client_name: client_name, due_date: as_of + net_days.days,
                                  receivable_account: receivable_account)
      )
      line_items.each { |src| src.copy_to(invoice) }
      invoice.save!

      # Advance schedule
      self.next_run_on = advance(next_run_on)
      self.active      = false if end_on && next_run_on > end_on
      save!

      # Optional auto-email; a draft is never sent, it waits for approval.
      if email_on_generate && invoice.approved? && contact&.email.present?
        InvoiceMailer.send_invoice(invoice, to: contact.email).deliver_later
        invoice.invoice.mark_sent!(quietly: true)
      end

      invoice
    end
  end

  private

  def sync_client_name_from_contact
    self.client_name = contact.name if contact && client_name.blank?
  end

  def advance(date)
    case frequency
    when "weekly"  then date + (7 * interval).days
    when "monthly" then date + interval.months
    when "yearly"  then date + interval.years
    end
  end
end
