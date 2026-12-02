# What customer invoice activity and supplier bill activity share; each says which side it is.
class Reports::ContactActivitiesController < Reports::BaseController
  def show
    render_report Reports::ContactActivity.new(organization: Current.organization, side: side, options: report_options)
  end
end
