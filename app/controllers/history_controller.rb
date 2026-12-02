require "csv"

# The organisation's history: every change the audit log holds, newest first,
# narrowed by person, kind of record and dates, and exportable.
class HistoryController < ApplicationController
  include Paginatable

  def index
    @people = Current.organization.users.order(:email_address)
    scope   = Current.organization.audit_events.recent.includes(:user)
    scope   = scope.where(user_id: params[:user_id]) if @people.any? { |u| u.id.to_s == params[:user_id].to_s }
    scope   = scope.where(subject_type: params[:kind]) if AuditEvent::KINDS.key?(params[:kind])
    scope   = scope.where(created_at: date(params[:from]).beginning_of_day..) if date(params[:from])
    scope   = scope.where(created_at: ..date(params[:to]).end_of_day)         if date(params[:to])

    respond_to do |format|
      format.html { @events = paginate(scope.includes(:subject)) }
      format.csv  { send_data csv(scope.limit(10_000)), filename: "history-#{Date.current.iso8601}.csv", type: "text/csv", disposition: "attachment" }
    end
  end

  private

  def date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end

  def csv(events)
    CSV.generate do |out|
      out << [ "When", "Who", "Kind", "What", "Action", "Changes" ]
      events.each do |event|
        cells = [ event.created_at.iso8601, event.user&.name.presence || event.user&.email_address, event.kind, event.subject_label, event.action, event.summary ]
        out << cells.map { |cell| cell.to_s.match?(Reports::CsvExport::FORMULA_START) ? "'#{cell}" : cell }
      end
    end
  end
end
