# Landing page listing every report, and the ones saved with their settings.
# Individual reports live under Reports::* (see app/controllers/reports/), one
# controller per report.
class ReportsController < ApplicationController
  def index
    @saved_reports = Current.organization.saved_reports.ordered
  end
end
