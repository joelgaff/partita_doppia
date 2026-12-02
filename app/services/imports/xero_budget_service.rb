module Imports
  # Imports Xero's Budget Manager export into a budget, as the file comes:
  #
  #   Account,Jan-26,Feb-26,...        the heading row, wherever it is
  #   Sales (200),"1,000.00",1200,...  an account as "Name (Code)", a figure a month
  #
  # Whatever sits above the heading row (the budget's name, the organisation,
  # the dates) is passed over, and so are section headings and total rows. An
  # account is found by its code, else by its name; one the chart doesn't have
  # is reported and never created. The months in the file are replaced whole,
  # so importing a corrected file again leaves no stale figures; other months
  # are left alone. A zero is an empty cell.
  class XeroBudgetService < BaseService
    MONTH_FORMATS = [ "%b-%y", "%b %y", "%b-%Y", "%b %Y", "%Y-%m" ].freeze
    COMPUTED      = /\A(total\b|gross profit|net profit|operating profit|net income|net loss)/i

    def initialize(source, budget:)
      @source, @budget = source, budget
      @months = []
    end

    # The months the file had columns for, once it has been read.
    attr_reader :months

    def call
      rows   = CSV.parse(@source.respond_to?(:read) ? @source.read : @source.to_s)
      at     = rows.index { |row| row.first.to_s.sub(/\A\*/, "").strip.casecmp?("account") }
      return Result.new(errors: [ %(This doesn't look like a budget export: no row starting "Account") ]) unless at
      months = rows[at].each_with_index.filter_map { |cell, i| (month = month_for(cell)) && [ i, month ] }
      return Result.new(errors: [ "This budget export has no month columns (expected headings like Jan-26)" ]) if months.empty?

      @months = months.map(&:last).sort
      result  = Result.new
      Budget.transaction do
        @budget.lines.where(month: @months).delete_all
        rows.drop(at + 1).each do |row|
          label   = row.first.to_s.strip
          figures = months.filter_map { |i, month| (amount = money(row[i])) && !amount.zero? && [ month, amount ] }
          next if label.empty? || figures.empty? && !label.include?("(")   # a section heading, or a blank line
          account = account_for(label)
          if account.nil?
            next if label.match?(COMPUTED)
            result.skipped += 1
            result.errors << "#{label}: not in the chart of accounts"
            next
          end
          figures.each do |month, amount|
            line = @budget.lines.find_or_initialize_by(account: account, month: month)
            line.amount = line.new_record? ? amount : line.amount + amount   # the same account on two rows adds up
            line.save!
            result.created += 1
          end
        end
      end
      result
    end

    private

    def month_for(cell)
      text = cell.to_s.strip
      return nil if text.empty?
      MONTH_FORMATS.each do |format|
        return Date.strptime(text, format).beginning_of_month
      rescue Date::Error
        next
      end
      nil
    end

    def money(cell)
      text = cell.to_s.strip.delete(",$ ")
      text = "-#{text[1..-2]}" if text.start_with?("(") && text.end_with?(")")
      text.match?(/\A-?\d*\.?\d+\z/) ? BigDecimal(text).round(2) : nil
    end

    # "Sales (200)" by its code, then by the name before the brackets; a bare name by name.
    def account_for(label)
      name, code = label.match(/\A(.*?)\s*\(([^()]+)\)\z/)&.captures
      accounts = Plutus::Account.where(tenant: @budget.organization)
      (code.present? && accounts.find_by(code: code)) || accounts.where("lower(name) = ?", (name || label).strip.downcase).first
    end
  end
end
