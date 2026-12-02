class Reports::AccountsReceivableAgingsController < Reports::BaseController
  def show
    render_report Reports::AccountsReceivableAging.new(organization: Current.organization, options: report_options(defaults: { preset: nil }))
  end
end
