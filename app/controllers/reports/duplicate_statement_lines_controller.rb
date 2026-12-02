class Reports::DuplicateStatementLinesController < Reports::BaseController
  def show
    render_report Reports::DuplicateStatementLines.new(organization: Current.organization, options: report_options)
  end

  protected

  def report_type = "duplicate_statement_lines"
end
