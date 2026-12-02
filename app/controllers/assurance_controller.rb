# A second look at the audit log, the way Xero's Assurance dashboard takes
# one: who has been active, and the changes most worth checking.
class AssuranceController < ApplicationController
  TABS = { "activity" => "User activity", "bank" => "Bank accounts", "contacts" => "Contacts", "documents" => "Invoices and bills" }.freeze
  CONTACT_FIELDS = %w[email tax_number account_number address city region postal_code country].freeze

  def show
    @tab    = TABS.key?(params[:tab]) ? params[:tab] : "activity"
    events  = Current.organization.audit_events.recent.includes(:user, :subject)
    case @tab
    when "activity"
      @days  = ((Date.current - 370)..Date.current).to_a   # 53 weeks
      counts = Current.organization.audit_events.where(created_at: @days.first.beginning_of_day..).where.not(user_id: nil)
                      .group(:user_id, Arel.sql("date(created_at)")).count
      @people = Current.organization.users.order(:email_address).map { |user| [ user, @days.to_h { |day| [ day, counts[[ user.id, day.iso8601 ]] || 0 ] } ] }
    when "bank"      then @events = events.where(subject_type: "BankAccount").limit(200)
    when "contacts"  then @events = events.where(subject_type: "Contact", action: "updated").limit(500).select { |e| e.changed_fields.keys.intersect?(CONTACT_FIELDS) }
    when "documents" then @events = events.where(subject_type: "Document").where("action = 'destroyed' OR (settled AND action IN ('updated', 'voided'))").limit(200)
    end
  end
end
