# Email a customer their statement (activity over a period, or what is outstanding), PDF attached.
class Api::V1::StatementsController < Api::V1::BaseController
  slows_sending only: :create

  def create
    given     = fields(:statement, :contact_id, :email, :from, :to, :kind)
    contact   = Current.organization.contacts.find(given[:contact_id])
    to        = addresses(given[:email], :email)&.first or return
    statement = Statement.new(organization: Current.organization, contact: contact, from: date_in(given, :from), to: date_in(given, :to) || Date.current, kind: given[:kind])
    StatementMailer.send_statement(contact, to: to, period_from: statement.from, period_to: statement.to, kind: statement.kind).deliver_later
    AuditEvent.record!(organization: Current.organization, subject: contact, action: "statement sent",
                       changed_fields: { "to" => to, "period" => statement.activity? ? statement.period.label : "outstanding at #{statement.to.iso8601}" })
    render json: { contact_id: contact.id, email: to, kind: statement.kind, from: statement.from, to: statement.to }, status: :created
  end

  private

  def date_in(given, name)
    Date.iso8601(given[name].to_s) if given[name].present?
  rescue Date::Error
    raise InvalidParameter, "#{name} must be a date like 2026-05-01."
  end
end
