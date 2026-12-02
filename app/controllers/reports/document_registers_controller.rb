# What the invoice register and the bill register share; each says which kind it lists.
class Reports::DocumentRegistersController < Reports::BaseController
  def show
    render_report Reports::DocumentRegister.new(organization: Current.organization, kind: kind, options: report_options)
  end
end
