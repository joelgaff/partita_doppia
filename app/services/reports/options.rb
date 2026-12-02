module Reports
  # What a report was asked for: its dates, how many columns, which filters and
  # what to show. Read from the query string, written back to it for links,
  # exports and saved reports. Anything unreadable falls back to its default.
  class Options
    include ActiveModel::Model
    include ActiveModel::Attributes

    UNITS    = %w[month quarter year].freeze
    BASES    = %w[accrual cash].freeze
    MAX_COMPARE = 11
    DEFAULTS = { preset: "year_to_date" }.freeze

    attribute :from, :date
    attribute :to, :date
    attribute :preset, :string
    attribute :compare_count, :integer, default: 0
    attribute :compare_unit, :string, default: "month"
    attribute :split, :string
    attribute :basis, :string, default: "accrual"
    attribute :zero_rows, :boolean, default: false
    attribute :show_codes, :boolean, default: true
    attribute :decimals, :boolean, default: true
    attribute :percent_of_income, :boolean, default: false
    attribute :total, :boolean, default: false
    attribute :ytd, :boolean, default: false
    attribute :average, :boolean, default: false   # a monthly-average column for the financial year so far
    attribute :tracking_option_ids, default: -> { [] }
    attribute :account_ids, default: -> { [] }
    attribute :contact_id, :integer
    # What some reports narrow or widen by. A report that takes one says which values it knows.
    attribute :detail, :boolean, default: false   # every line behind the totals
    attribute :status, :string                    # a document status (the registers)
    attribute :source, :string                    # a kind of ledger entry (the journal report)
    attribute :age_by, :string                    # "date" to age from the document's date rather than its due date
    attribute :days, :integer                     # how wide an aging bucket is
    attribute :budget_id, :integer

    SETTINGS = %w[compare_count compare_unit split basis zero_rows show_codes decimals percent_of_income total ytd average contact_id budget_id
                  detail status source age_by days].freeze
    LISTS    = %w[tracking_option_ids account_ids].freeze
    KEYS     = (%w[from to as_of preset] + SETTINGS).freeze

    attr_reader :today, :fiscal_year_end_month, :defaults

    # `defaults` may name the preset a report opens on; `preset: nil` is a
    # point-in-time report, which opens on today with no start date.
    def self.from_params(params, today: Date.current, fiscal_year_end_month: 12, defaults: {})
      params = ActionController::Parameters.new(params) unless params.respond_to?(:permit)
      given  = params.permit(*KEYS, *LISTS.map { |k| { k => [] } }).to_h
      new(today: today, fiscal_year_end_month: fiscal_year_end_month, defaults: defaults).tap { |o| o.read(given) }
    end

    def initialize(today: Date.current, fiscal_year_end_month: 12, defaults: {})
      super()
      @today, @fiscal_year_end_month = today, fiscal_year_end_month.to_i.clamp(1, 12)
      @defaults = DEFAULTS.merge(defaults.symbolize_keys)
    end

    def read(given)
      given = given.to_h.stringify_keys
      # A report's own defaults (say, a column a month) stand until the setting is sent, even sent blank.
      assign_attributes(defaults.stringify_keys.slice(*SETTINGS).except(*given.keys))
      assign_attributes(given.slice(*SETTINGS).compact_blank)
      self.account_ids         = Array(given["account_ids"]).compact_blank.map(&:to_i).uniq
      self.tracking_option_ids = Array(given["tracking_option_ids"]).filter_map { |id| tracking_filter(id) }.uniq
      self.compare_count = (compare_count || 0).clamp(0, MAX_COMPARE)
      self.compare_unit  = "month"   unless UNITS.include?(compare_unit)
      self.split         = nil       unless UNITS.include?(split)
      self.basis         = "accrual" unless BASES.include?(basis)
      read_dates(given)
    end

    def period      = Period.new(from: from, to: to)
    def as_of       = to
    def preset_name = Period::PRESETS[preset&.to_sym]
    def cash?       = basis == "cash"
    def comparing?  = compare_count.positive?
    def filtered_by_tracking? = tracking_option_ids.any?

    # Only what differs from the defaults, as strings: the shortest link that
    # reproduces this report. A preset is carried by name, so it keeps moving
    # with the calendar.
    def to_query
      blank = self.class.new(today: today, fiscal_year_end_month: fiscal_year_end_month, defaults: defaults).tap { |o| o.read({}) }
      query = {}
      if preset
        query["preset"] = preset unless preset == blank.preset
      elsif [ from, to ] != [ blank.from, blank.to ] || blank.preset
        query["from"] = from.iso8601 if from
        query["to"]   = to.iso8601
      end
      SETTINGS.each do |key|
        value = public_send(key)
        next if value == blank.public_send(key)
        query[key] = value.in?([ true, false ]) ? (value ? "1" : "0") : value.to_s   # nil, where the report's default isn't, goes as blank
      end
      LISTS.each { |list| query[list] = public_send(list).map(&:to_s) if public_send(list).any? }
      query
    end

    # These options with some settings changed. Naming a date drops the preset.
    def merge(changes)
      changes = changes.stringify_keys.transform_values { |v| v.in?([ true, false ]) ? (v ? "1" : "0") : v }
      query   = to_query
      query   = query.except("preset") if changes.keys.intersect?(%w[from to as_of])
      query   = query.except("from", "to") if changes["preset"].present?
      self.class.new(today: today, fiscal_year_end_month: fiscal_year_end_month, defaults: defaults).tap { |o| o.read(query.merge(changes)) }
    end

    def ==(other) = other.is_a?(Options) && attributes == other.attributes
    alias eql? ==
    def hash = attributes.hash

    private

    def read_dates(given)
      default = preset_period(defaults[:preset]) || Period.new(from: nil, to: today)
      chosen  = preset_period(given["preset"])
      custom_from, custom_to = date(given["from"]), date(given["to"]) || date(given["as_of"])

      if chosen
        self.preset, self.from, self.to = given["preset"].to_s, chosen.from, chosen.to
      elsif custom_from || custom_to
        self.preset = nil
        self.from, self.to = custom_from || default.from, custom_to || default.to
        self.from, self.to = to, from if from && from > to
      else
        self.preset, self.from, self.to = defaults[:preset]&.to_s, default.from, default.to
      end
    end

    # An option's id, or "none:<category id>" for lines with no option of that category.
    def tracking_filter(value)
      case value.to_s
      when /\A\d+\z/      then value.to_i
      when /\Anone:\d+\z/ then value.to_s
      end
    end

    def preset_period(name) = Period.preset(name, today: today, fiscal_year_end_month: fiscal_year_end_month)

    def date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      nil
    end
  end
end
