class Reports::AccountsReceivableAgingsController < Reports::BaseController
  def show
    render_report Reports::AccountsReceivableAging.new(organization: Current.organization, options: report_options(defaults: { preset: nil }),
                                                       detail: params[:detail] == "1", age_by: params[:age_by], days: params[:days])
  end
end
