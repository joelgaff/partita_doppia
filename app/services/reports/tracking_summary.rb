module Reports
  # One tracking category at a glance: income, expenses and the net for each
  # of its options, for the lines carrying none, and in total. The same lines
  # as the profit and loss by tracking, with the accounts rolled up.
  class TrackingSummary < ProfitAndLossByTracking
    def self.sections = []

    def title = "Tracking summary: #{category.name}"

    def to_table
      rows = columns.map do |column|
        income   = sum(:income, column.period) + sum(:other_income, column.period)
        expenses = sum(:cost_of_sales, column.period) + sum(:operating_expense, column.period) + sum(:other_expense, column.period)
        Table::Row.new(kind: column.key == "total" ? :total : :row, cells: [ column.label, income, expenses, income - expenses ])
      end
      Table.new(title: title, subtitle: heading, rows: rows,
                columns: [ Table::Column.new(label: category.name, type: :text) ] + %w[Income Expenses Net].map { |l| Table::Column.new(label: l, type: :money) })
    end
  end
end
