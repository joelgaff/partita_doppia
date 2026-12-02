module ReportsHelper
  # One figure in a report. With an account and a period column behind it, it
  # links to that account's ledger for the column's dates.
  def report_amount(value, account: nil, column: nil, options: nil)
    return "" if value.nil?
    text = report_money(value, decimals: options.nil? || options.decimals)
    return text unless account && column&.period && !column.period.is_a?(Reports::BudgetPeriod)   # a budget figure has no transactions
    dates  = { from: column.period.from&.iso8601, to: column.period.to&.iso8601 }.compact
    filter = { tracking_option_ids: options&.tracking_option_ids.presence }.compact   # the transactions behind a filtered figure are filtered too
    link_to text, reports_general_ledger_path(account_id: account.id, **dates, **filter), data: { turbo_frame: "_top" }
  end

  # $1,234.50, -$8.00, or whole dollars when decimals are off.
  def report_money(value, decimals: true) = number_to_currency(value, precision: decimals ? 2 : 0)

  def report_cell(cell, column, row, options)
    case column.type
    when :money   then report_amount(cell, account: row.account, column: column.source, options: options)
    when :percent then cell.nil? ? "" : "#{number_with_precision(cell, precision: 1)}%"
    else
      text = cell.is_a?(Date) ? cell.strftime("%b %-d, %Y") : cell
      path = column.source == :record && row.record && entry_path_for(row.record)
      path ? link_to(text, path, data: { turbo_frame: "_top" }) : text
    end
  end

  REPORT_ROW_CLASSES = { section: "section", subtotal: "subtotal", total: "grand-total", note: "detail" }.freeze

  # What a report page is about besides its options, kept through every link.
  REPORT_SUBJECTS = %w[account_id tracking_category_id source bank_account_id statement_balance detail status age_by days].freeze

  # This report's address with these options, for the export links.
  def report_path_with(options, **extra) = url_for(report_query(options).merge(extra).merge(only_path: true))

  # Everything that makes this page this report: its options, what it is about, and the saved report it came from.
  def report_query(options) = request.query_parameters.slice(*REPORT_SUBJECTS, "saved").merge(options.to_query)

  # Hidden fields carrying a report's settings into a save form, as options[...].
  def report_option_fields(options)
    safe_join(request.query_parameters.slice(*REPORT_SUBJECTS).merge(options.to_query).flat_map do |key, value|
      value.is_a?(Array) ? value.map { |v| hidden_field_tag("options[#{key}][]", v, id: nil) } : [ hidden_field_tag("options[#{key}]", value, id: nil) ]
    end)
  end

  def report_preset_choices(report)
    names = report.class.as_of? ? Reports::Period::PRESETS.slice(:this_month, :last_month, :last_quarter, :last_financial_year) : Reports::Period::PRESETS
    [ [ "Custom dates", "" ] ] + names.map { |key, name| [ report.class.as_of? ? "End of #{name.downcase}" : name, key.to_s ] }
  end

  # The projected balance as a line: points for an inline SVG polyline, and
  # where the zero line falls when the balance crosses it. No chart library.
  def projection_chart(series, width: 600, height: 160, pad: 10)
    values = series.map { |_, balance| balance.to_f }
    low, high = [ values.min, 0 ].min, [ values.max, 0 ].max
    span = (high - low).nonzero? || 1.0
    y = ->(value) { (pad + (height - 2 * pad) * (high - value) / span).round(1) }
    step = series.size > 1 ? width.to_f / (series.size - 1) : 0
    { width: width, height: height, points: values.each_with_index.map { |v, i| "#{(i * step).round(1)},#{y.(v)}" }.join(" "),
      zero: (y.(0) if values.min.negative?) }
  end
end
