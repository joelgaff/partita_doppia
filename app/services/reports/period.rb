module Reports
  # A stretch of days a report column covers. `from` may be nil: everything up
  # to `to`, which is how a balance sheet column reads.
  class Period
    PRESETS = {
      this_month:          "This month",
      last_month:          "Last month",
      this_quarter:        "This quarter",
      last_quarter:        "Last quarter",
      this_financial_year: "This financial year",
      last_financial_year: "Last financial year",
      month_to_date:       "Month to date",
      quarter_to_date:     "Quarter to date",
      year_to_date:        "Year to date"
    }.freeze

    MONTHS = { month: 1, quarter: 3, year: 12 }.freeze

    attr_reader :from, :to

    def initialize(from:, to:, label: nil)
      @from, @to, @label = from, to, label
    end

    # The named range around `today`. Quarters and years follow the financial
    # year, which ends on the last day of `fiscal_year_end_month`.
    def self.preset(name, today: Date.current, fiscal_year_end_month: 12)
      name = name.to_s.to_sym
      return unless PRESETS.key?(name)

      month   = today.beginning_of_month
      year    = fiscal_year_start(today, fiscal_year_end_month)
      quarter = year >> ((months_between(year, month) / 3) * 3)
      from, to =
        case name
        when :this_month          then [ month, month.end_of_month ]
        when :last_month          then [ month << 1, (month << 1).end_of_month ]
        when :this_quarter        then [ quarter, (quarter >> 2).end_of_month ]
        when :last_quarter        then [ quarter << 3, (quarter << 1).end_of_month ]
        when :this_financial_year then [ year, (year >> 11).end_of_month ]
        when :last_financial_year then [ year << 12, (year << 1).end_of_month ]
        when :month_to_date       then [ month, today ]
        when :quarter_to_date     then [ quarter, today ]
        when :year_to_date        then [ year, today ]
        end
      new(from: from, to: to)
    end

    def self.fiscal_year_start(date, end_month = 12)
      start = Date.new(date.year, end_month, 1) >> 1
      start > date ? start << 12 : start
    end

    def self.months_between(earlier, later) = (later.year - earlier.year) * 12 + later.month - earlier.month

    # The `count` periods before this one, nearest first, each a month, quarter
    # or year earlier. A period that ends on a month's last day stays that way.
    def previous(count, unit)
      step = MONTHS.fetch(unit.to_sym)
      (1..count).map { |n| shifted(-step * n) }
    end

    # One period per month, quarter or year the range touches, clipped to it.
    def split(unit)
      step    = MONTHS.fetch(unit.to_sym)
      start   = unit.to_sym == :month ? from.beginning_of_month : Date.new(from.year, ((from.month - 1) / step) * step + 1, 1)
      periods = []
      while start <= to
        finish = (start >> (step - 1)).end_of_month
        periods << self.class.new(from: [ start, from ].max, to: [ finish, to ].min)
        start >>= step
      end
      periods
    end

    def label
      @label ||
        if to.nil?              then from ? "From #{long(from)}" : "All dates"
        elsif from.nil?         then "To #{long(to)}"
        elsif whole_month?      then from.strftime("%b %Y")
        elsif whole_year?       then from.year.to_s
        elsif from.year == to.year then "#{from.strftime('%b %-d')} – #{long(to)}"
        else "#{long(from)} – #{long(to)}"
        end
    end

    def ==(other) = other.is_a?(Period) && from == other.from && to == other.to
    alias eql? ==
    def hash = [ from, to ].hash

    private

    def shifted(months)
      new_to = to >> months
      new_to = new_to.end_of_month if to == to.end_of_month
      self.class.new(from: from && from >> months, to: new_to)
    end

    def whole_month? = from.day == 1 && to == from.end_of_month
    def whole_year?  = from.yday == 1 && to == from.end_of_year
    def long(date)   = date.strftime("%b %-d, %Y")
  end

  # The same dates, read from a budget rather than the books. A report keeps
  # figures by period, so the two must not be mistaken for each other.
  class BudgetPeriod < Period
    def ==(other) = other.is_a?(BudgetPeriod) && super
    alias eql? ==
    def hash = [ :budget, from, to ].hash
  end
end
