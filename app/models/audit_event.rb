# One line of the organisation's history: who did what to which record, and
# for an edit which fields changed. Written by Auditable; never changed after.
class AuditEvent < ApplicationRecord
  belongs_to :organization
  belongs_to :user, optional: true
  belongs_to :subject, polymorphic: true, optional: true   # nil once the record is gone; subject_label still names it

  KINDS = { "Document" => "Documents", "Payment" => "Payments", "Contact" => "Contacts", "BankAccount" => "Bank accounts",
            "Plutus::Account" => "Accounts", "OrganizationSettings" => "Settings", "User" => "People", "Import" => "Imports" }.freeze

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def readonly? = persisted?

  def kind = KINDS[subject_type] || subject_type

  # Who did it; a change with nobody signed in (a nightly job, a bank feed) is the app's own.
  def actor = user&.name.presence || user&.email_address || "Automatic"

  # "email: a@x → b@x; phone: (empty) → 555", with a secret field just named; "12 created" for an import.
  def summary
    changed_fields.map { |field, change|
      next "#{change} #{field.humanize.downcase}" if change.is_a?(Numeric)   # an import's counts
      next "#{field.humanize.downcase} changed" unless change.is_a?(Array)
      "#{field.humanize.downcase}: #{change.first.presence || '(empty)'} → #{change.last.presence || '(empty)'}"
    }.join("; ")
  end
end
