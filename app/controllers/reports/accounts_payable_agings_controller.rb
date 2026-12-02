class Reports::AccountsPayableAgingsController < Reports::BaseController
  def show
    render_report Reports::AccountsPayableAging.new(organization: Current.organization, options: report_options(defaults: { preset: nil }))
  end
end
