module Reports
  # The ordered columns a report shows for a set of options. A period column
  # holds figures of its own; the rest (variance, total, percent) are worked out
  # from the period columns named in `of`.
  module Columns
    Column = Struct.new(:key, :kind, :label, :period, :of, keyword_init: true) do
      def period?  = kind == :period
      def derived? = !period?
    end

    # `as_of: true` is a point-in-time report (a balance sheet): each column is
    # everything up to a date, and totals across dates mean nothing.
    def self.build(options, as_of: false)
      main    = as_of ? Period.new(from: nil, to: options.to) : options.period
      periods = if options.split && !as_of then main.split(options.split)
      else [ main ] + main.previous(options.compare_count, options.compare_unit)
      end
      own = periods.each_with_index.map do |period, i|
        Column.new(key: "p#{i}", kind: :period, period: period, label: as_of ? period.to.strftime("%b %-d, %Y") : period.label)
      end

      columns = own.flat_map do |column|
        next [ column ] unless options.percent_of_income && !as_of
        [ column, Column.new(key: "#{column.key}_pct", kind: :percent, label: "%", of: [ column ]) ]
      end
      columns << Column.new(key: "variance", kind: :variance, label: "Variance", of: own) if own.size == 2 && !options.split
      columns << Column.new(key: "total", kind: :total, label: "Total", of: own) if options.total && options.split && own.size > 1 && !as_of
      if options.ytd && !as_of
        start = Period.fiscal_year_start(main.to, options.fiscal_year_end_month)
        columns << Column.new(key: "ytd", kind: :period, label: "YTD", period: Period.new(from: start, to: main.to))
      end
      columns
    end
  end
end
