# The organization's history (the audit log), newest first.
class Api::V1::HistoryController < Api::V1::BaseController
  def index
    scope = Current.organization.audit_events.recent
    kind  = choice(:kind, AuditEvent::KINDS.keys)
    scope = scope.where(subject_type: kind)                         if kind
    scope = scope.where(user_id: params[:user_id])                  if params[:user_id].present?
    scope = scope.where(subject_type: params[:subject_type])        if params[:subject_type].present?
    scope = scope.where(subject_id: params[:subject_id])            if params[:subject_id].present?
    from, to = date_params   # days; an event is at a time
    scope = scope.where(created_at: from.beginning_of_day..) if from
    scope = scope.where(created_at: ..to.end_of_day)         if to
    @events = paginate(scope)
  end
end
