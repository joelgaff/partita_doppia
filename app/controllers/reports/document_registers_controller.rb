# The invoice register and the bill register: one controller, told which by its route.
class Reports::DocumentRegistersController < Reports::BaseController
  def show
    render_report Reports::DocumentRegister.new(organization: Current.organization, kind: params[:kind], options: report_options,
                                                detail: params[:detail] == "1", status: params[:status])
  end

  protected

  def report_type = "#{params[:kind] == 'bill' ? 'bill' : 'invoice'}_register"
end
