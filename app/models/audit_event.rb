# One line of the organisation's history: who did what to which record, and
# for an edit which fields changed. Written by Auditable; never changed after.
class AuditEvent < ApplicationRecord
  belongs_to :organization
  belongs_to :user, optional: true
  belongs_to :subject, polymorphic: true, optional: true   # nil once the record is gone; subject_label still names it

  KINDS = { "Document" => "Documents", "Payment" => "Payments", "Contact" => "Contacts", "BankAccount" => "Bank accounts",
            "Plutus::Account" => "Accounts", "OrganizationSettings" => "Settings", "User" => "People", "Import" => "Imports", "ApiToken" => "API tokens", "BankRule" => "Bank rules", "TaxRate" => "Tax rates",
            "TrackingCategory" => "Tracking", "Budget" => "Budgets", "RecurringInvoice" => "Recurring invoices", "BankTransaction" => "Statement lines" }.freeze

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  # Write a line. Who did it is whoever is signed in, when they belong to the
  # organisation; their name is kept on the line as it was at the time, so
  # removing or renaming the person later doesn't rewrite the history.
  def self.record!(organization:, action:, subject: nil, subject_type: nil, subject_id: nil, subject_label: nil, changed_fields: {}, settled: false)
    user = Current.user if Current.user&.organization_id == organization.id
    label = user && (user.name.present? ? "#{user.name} (#{user.email_address})" : user.email_address)
    label = "#{label} via API token #{Current.api_token.name}" if label && Current.api_token
    create!(organization: organization, user: user, actor_label: label,
            subject_type: subject_type || subject.class.base_class.name, subject_id: subject_id || subject&.id,
            subject_label: (subject_label || subject.try(:name)).to_s.truncate(120), action: action, changed_fields: changed_fields, settled: settled)
  end

  def readonly? = persisted?

  def kind = KINDS[subject_type] || subject_type

  # Who did it; a change with nobody signed in (a nightly job, a bank feed) is the app's own.
  def actor = actor_label.presence || "Automatic"

  # "email: a@x → b@x; phone: (empty) → 555", with a secret field just named; "12 created" for an import.
  def summary
    changed_fields.map { |field, change|
      next "#{change} #{field.humanize.downcase}" if change.is_a?(Numeric)   # an import's counts
      next "#{field.humanize.downcase} #{change}" if change.is_a?(String) && change != "changed"   # a fact about the event: who a statement went to
      next "#{field.humanize.downcase} changed" unless change.is_a?(Array)
      "#{field.humanize.downcase}: #{change.first.presence || '(empty)'} → #{change.last.presence || '(empty)'}"
    }.join("; ")
  end
end
