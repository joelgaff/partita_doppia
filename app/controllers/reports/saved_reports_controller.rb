# Save as: a report kept under a name with its settings (Reports → Custom).
class Reports::SavedReportsController < ApplicationController
  before_action :set_saved_report, only: %i[show edit update destroy]

  def create
    type = params.dig(:saved_report, :report_type).to_s
    return redirect_to reports_path, alert: "That report can't be saved." unless SavedReport::TYPES.key?(type)

    report = Current.organization.saved_reports.build(report_type: type, name: params.dig(:saved_report, :name), options: given_options(type))
    if report.save
      redirect_to run_path(report), notice: "Saved as #{report.name}."
    else
      redirect_to report_path_for(type, report.options), alert: "Not saved: #{report.errors.full_messages.to_sentence}."
    end
  end

  # Running a saved report is opening its report with its settings.
  def show
    redirect_to run_path(@saved_report)
  end

  def edit; end

  # From the report page: keep the settings it is showing now. From the edit
  # page: the name, the star and which sections show.
  def update
    if params[:saved_report].blank?
      @saved_report.update!(options: given_options(@saved_report.report_type))
      redirect_to run_path(@saved_report), notice: "#{@saved_report.name} now opens with these settings."
    elsif @saved_report.update(layout_params)
      redirect_to run_path(@saved_report), notice: "Saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @saved_report.destroy!
    redirect_to reports_path, notice: "#{@saved_report.name} deleted."
  end

  private

  def set_saved_report
    @saved_report = Current.organization.saved_reports.find_by(id: params[:id]) or head :not_found
  end

  # The settings the page sent, reduced to what this kind of report reads.
  def given_options(type) = SavedReport.clean_options(type, params.fetch(:options, {}))

  def layout_params
    attrs = params.require(:saved_report).permit(:name, :favorite, shown_sections: [])
    shown = attrs.delete(:shown_sections)
    attrs[:hidden_sections] = @saved_report.sections - shown if shown
    attrs
  end

  def run_path(report) = report_path_for(report.report_type, report.run_params)
  def report_path_for(type, query) = public_send("reports_#{type}_path", query)
end
