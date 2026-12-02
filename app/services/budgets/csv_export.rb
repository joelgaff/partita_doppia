require "csv"

module Budgets
  # A budget's grid as a file, in the layout Xero's Budget Manager exports and
  # Imports::XeroBudgetService reads: "Name (Code)", then a column a month.
  class CsvExport
    def initialize(grid)
      @grid = grid
    end

    def filename = "#{@grid.budget.name.parameterize.presence || 'budget'}-#{@grid.months.first.strftime('%Y-%m')}.csv"

    def to_csv
      CSV.generate do |csv|
        csv << [ "Account" ] + @grid.months.map { |month| month.strftime("%b-%y") }
        @grid.accounts.each do |account|
          label = account.code.present? ? "#{account.name} (#{account.code})" : account.name
          label = "'#{label}" if label.match?(Reports::CsvExport::FORMULA_START)   # a spreadsheet would run it as a formula
          csv << [ label ] + @grid.months.map { |month| (amount = @grid.amount(account, month)) && format("%.2f", amount) }
        end
      end
    end
  end
end
