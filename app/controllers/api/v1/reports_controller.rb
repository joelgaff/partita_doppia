# Every report in Reports::Catalog at /api/v1/reports/<key>, as the table the
# page, the CSV and the PDF are drawn from. A saved report runs the same way,
# from its own settings.
class Api::V1::ReportsController < Api::V1::BaseController
  rescue_from(Reports::Builder::MissingSubject) { |e| render_error :bad_request, "invalid_parameter", e.message }
  rescue_from(Reports::Builder::NoBudget) { render_error :bad_request, "invalid_parameter", "There is no budget to report on; make one, or pass budget_id." }

  def index
    @entries = Reports::Catalog::ENTRIES.select { |entry| entry.savable? || entry.key == "cash_projection" }
  end

  def show
    @saved   = Current.organization.saved_reports.find(params[:id]) if params[:id]
    given    = @saved ? ActionController::Parameters.new(@saved.options) : params
    readable!(given)
    @builder = Reports::Builder.new(@saved&.report_type || params[:key], organization: Current.organization, params: given)
    @table   = @builder.report.to_table
    @table   = @table.titled(@saved.name).without_sections(@saved.hidden_sections) if @saved
  end

  private

  # Reports::Options falls back to its defaults on what it can't read, which
  # suits a page. A caller here is told instead.
  def readable!(given)
    %i[from to as_of].each do |name|
      next if given[name].blank?
      Date.iso8601(given[name].to_s)
    rescue Date::Error
      raise InvalidParameter, "#{name} must be a date like 2026-05-01."
    end
    presets = Reports::Period::PRESETS.keys.map(&:to_s)
    raise InvalidParameter, "preset must be one of: #{presets.join(', ')}." if given[:preset].present? && presets.exclude?(given[:preset].to_s)
  end
end
