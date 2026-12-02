module Reports
  # The cash summary's movements rolled up as a statement of cash flows
  # (direct method): operating, investing and financing. An account's kind
  # decides where its cash goes (CashFlowStatement.activity_of): fixed and
  # other non-current assets are investing, equity and long-term debt are
  # financing, and everything else, income and expenses included, is operating.
  class CashFlowStatement < CashSummary
    INVESTING = %w[FIXED NONCURRENT].freeze
    FINANCING = %w[TERMLIAB EQUITY].freeze

    def self.offers   = %i[compare zero_rows show_codes decimals]
    def self.sections = [ "Operating activities", "Investing activities", "Financing activities" ]
    def self.defaults = {}

    def self.activity_of(account)
      kind = account.xero_type.to_s.upcase.gsub(/[^A-Z]/, "")
      return :investing if INVESTING.include?(kind)
      return :financing if FINANCING.include?(kind) || account.type == "Plutus::Equity"
      :operating
    end

    def title = "Cash flow statement"

    def to_table
      by_activity = other.group_by { |a| self.class.activity_of(a) }
      operating, investing, financing = %i[operating investing financing].map { |key| by_activity[key] || [] }
      statement_table([
        section_row("Operating activities"),
        sum_row(:row, "Receipts from customers") { |p| total(income, p) },
        sum_row(:row, "Payments to suppliers and employees") { |p| total(expenses, p) },
        sum_row(:row, "Other operating cash") { |p| total(operating, p) },
        sum_row(:subtotal, "Net cash from operating activities") { |p| surplus(p) + total(operating, p) },
        section_row("Investing activities"), *flow_rows(investing),
        sum_row(:subtotal, "Net cash from investing activities") { |p| total(investing, p) },
        section_row("Financing activities"), *flow_rows(financing),
        sum_row(:subtotal, "Net cash from financing activities") { |p| total(financing, p) },
        sum_row(:total, "Net cash flows") { |p| net(p) },
        balance_row("Opening cash") { |p| opening(p) },
        balance_row("Closing cash", kind: :total) { |p| opening(p) + net(p) }
      ])
    end
  end
end
