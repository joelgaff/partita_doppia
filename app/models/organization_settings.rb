class OrganizationSettings < ApplicationRecord
  belongs_to :organization
  include Auditable
  audited organization: ->(s) { s.organization }, label: ->(_) { "Settings" },
          only: %w[lock_date financial_year_end_month invoice_prefix receivable_account_id payable_account_id bank_account_id
                   billable_income_account_id email_from_name email_reply_to email_copy_to mailing_address]
  belongs_to :bank_account,       optional: true
  belongs_to :receivable_account, class_name: "Plutus::Asset",     optional: true
  belongs_to :payable_account,    class_name: "Plutus::Liability", optional: true
  belongs_to :billable_income_account, class_name: "Plutus::Revenue", optional: true   # where a picked-up billable expense goes on an invoice

  scoped_to_organization :bank_account, :receivable_account, :payable_account, :billable_income_account, organization: ->(s) { s.organization }

  NUMBER_WIDTH = 4   # INV-0001; the digits grow past four on their own

  normalizes :invoice_prefix, with: ->(p) { p.to_s.strip }
  normalizes :email_from_name, :email_reply_to, :email_copy_to, with: ->(v) { v.to_s.strip.presence }
  normalizes :mailing_address, with: ->(v) { v.to_s.lines.map(&:strip).join("\n").strip.presence }
  validates :email_reply_to, :email_copy_to, format: { with: URI::MailTo::EMAIL_REGEXP, message: "must be an email address" }, allow_nil: true
  validates :email_from_name, length: { maximum: 80 }

  # The name mail goes out under: what was set, else the organisation itself.
  def email_sender_name = email_from_name.presence || organization.name

  # The mailing address, a line per line, and the sentence invoices put in front of it.
  def mailing_address_lines = mailing_address.to_s.lines.map(&:strip).compact_blank
  def payment_instructions_lead = "Make payments to #{organization.name} and send to"
  validates :invoice_next_number, numericality: { only_integer: true, greater_than_or_equal_to: 1 }, allow_nil: true
  validates :financial_year_end_month, inclusion: { in: 1..12, message: "must be a month" }
  validate  :control_accounts_stay_set
  validate  :billable_income_is_revenue

  # The first day of the financial year a date falls in. The year ends on the
  # last day of `financial_year_end_month`.
  def financial_year_start(date = Date.current) = Reports::Period.fiscal_year_start(date, financial_year_end_month)

  # Which documents post to each control account.
  CONTROL_ACCOUNTS = { receivable_account: :invoices, payable_account: :bills }.freeze

  # A control account may change, but not go blank while documents post to it.
  def control_accounts_stay_set
    CONTROL_ACCOUNTS.each do |attr, documents|
      next unless public_send("#{attr}_id").nil? && public_send("#{attr}_id_was").present?
      next unless organization.documents.public_send(documents).exists?
      errors.add(attr, "can't be cleared while #{documents} post to it; pick another account instead")
    end
  end

  # The revenue-typed association loads nothing for an expense account's id, so check the id itself.
  def billable_income_is_revenue
    return if billable_income_account_id.nil? || billable_income_account.present?
    errors.add(:billable_income_account, "must be a revenue account")
  end

  # The number the next invoice gets: the prefix plus the first free number at
  # or after the counter. Until a counter is set, that is one past the highest
  # invoice already carrying the prefix.
  def next_invoice_number
    "#{invoice_prefix}#{format("%0#{NUMBER_WIDTH}d", first_free_invoice_number)}"
  end

  # An invoice was saved with this number: if it is in our sequence, the
  # counter moves to the next free number past it. Numbers under another
  # prefix are not ours.
  def advance_invoice_sequence!(number)
    n = number_within_sequence(number) or return
    used = used_invoice_numbers.to_set
    update!(invoice_next_number: first_free_invoice_number(used, from: [ first_free_invoice_number(used), n + 1 ].max))
  end

  private

  def number_within_sequence(number)
    m = number.to_s.match(/\A#{Regexp.escape(invoice_prefix)}(\d+)\z/) or return nil
    m[1].to_i
  end

  # Every number under the prefix that an invoice already carries.
  def used_invoice_numbers
    Invoice.joins(:document).where(documents: { organization_id: organization_id }).where.not(number: nil)
           .pluck(:number).filter_map { |n| number_within_sequence(n) }
  end

  def first_free_invoice_number(used = used_invoice_numbers.to_set, from: nil)
    n = from || invoice_next_number || (used.max || 0) + 1
    n += 1 while used.include?(n)
    n
  end
end
