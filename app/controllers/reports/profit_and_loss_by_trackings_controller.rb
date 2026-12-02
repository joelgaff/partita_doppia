# A report about one tracking category: the one asked for, else the first.
class Reports::ProfitAndLossByTrackingsController < Reports::BaseController
  def show
    report_options
    @categories = Current.organization.tracking_categories.ordered.includes(:options).to_a
    @category   = @categories.find { |c| c.id.to_s == params[:tracking_category_id].to_s } || @categories.first
    return nothing_to_report unless @category
    render_report report_class.new(organization: Current.organization, category: @category, options: @options)
  end
end
