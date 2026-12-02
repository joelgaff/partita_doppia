class Api::V1::SavedReportsController < Api::V1::BaseController
  def index
    @saved_reports = paginate(Current.organization.saved_reports.ordered)
  end

  def show
    @saved_report = Current.organization.saved_reports.find(params[:id])
  end
end
