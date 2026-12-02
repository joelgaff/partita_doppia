# Writes the organisation's history (AuditEvent) as records are made, changed
# and removed. A model says what of itself is worth a line:
#
#   audited organization: ->(c) { c.organization }, label: ->(c) { c.name },
#           only: %w[name email tax_number], secret: %w[tax_number]
#
# `also:` adds changes kept on another row saved with it (a document's type
# record). Only the fields named are looked at, so housekeeping (timestamps, sign-in
# codes, counters) never makes a line. A secret field is recorded as
# "changed", never by value. Imports (Current.importing) write nothing: they
# would bury everything else. The line is written inside the same transaction
# as the change, so one never exists without the other.
module Auditable
  extend ActiveSupport::Concern

  class_methods do
    def audited(organization:, label:, only:, secret: [], settled: nil, also: nil)
      class_attribute :audit_config, instance_writer: false
      self.audit_config = { organization: organization, label: label, only: only.map(&:to_s), secret: secret.map(&:to_s), settled: settled, also: also }
      after_create  { record_audit!("created", saved_changes) }
      after_update  { record_audit!("updated", saved_changes.slice(*audit_config[:only]).merge(audit_config[:also]&.call(self).to_h)) }
      after_destroy { record_audit!("destroyed", {}) }
    end
  end

  # Also called directly for the steps that skip callbacks (a void).
  def record_audit!(action, changes = {}, settled: nil)
    return if Current.importing
    config = audit_config
    organization = config[:organization].call(self)
    return unless organization.is_a?(Organization) && organization.persisted?
    fields = (action == "updated" ? changes : changes.slice(*config[:only])).to_h do |field, (from, to)|
      [ field, config[:secret].include?(field) ? "changed" : [ from.as_json, to.as_json ] ]
    end
    return if action == "updated" && fields.empty?
    AuditEvent.create!(organization: organization, user: (Current.user if Current.user&.organization_id == organization.id),
                       subject_type: self.class.base_class.name, subject_id: id, subject_label: config[:label].call(self).to_s.truncate(120),
                       action: action, changed_fields: fields, settled: settled.nil? ? (config[:settled] ? !!config[:settled].call(self) : false) : settled)
  end
end
