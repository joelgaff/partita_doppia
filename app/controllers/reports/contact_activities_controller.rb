# Customer invoice activity and supplier bill activity: one controller, told which by its route.
class Reports::ContactActivitiesController < Reports::BaseController
  def show
    render_report Reports::ContactActivity.new(organization: Current.organization, side: params[:side], options: report_options)
  end

  protected

  def report_type = params[:side] == "payable" ? "supplier_activity" : "customer_activity"
end
