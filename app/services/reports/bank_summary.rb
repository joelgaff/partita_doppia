module Reports
  # Each bank account and card over a period: what it opened with, money
  # received, money spent and what it closed with. Every figure reads as the
  # statement would (a card's balance owing is negative), so opening plus
  # received less spent is closing on every row.
  class BankSummary < BaseReport
    def self.offers = %i[show_codes decimals]

    def title = "Bank summary"

    def to_table
      rows = bank_accounts.filter_map do |bank|
        received, spent = sides(period)[bank.account_id]
        opening = before(period) ? sides(before(period))[bank.account_id].then { |d, c| d - c } : BigDecimal("0")
        next if bank.archived? && [ opening, received, spent ].all?(&:zero?)
        Table::Row.new(kind: :row, account: bank.account, cells: lead(bank.code, bank.name) + [ opening, received, spent, opening + received - spent ])
      end
      totals = (-4..-1).map { |i| rows.sum(BigDecimal("0")) { |r| r.cells[i] } }
      Table.new(title: title, subtitle: heading, rows: rows + [ Table::Row.new(kind: :total, cells: lead(nil, "Total") + totals) ],
                columns: lead_columns + [ [ "Opening", nil ], [ "Received", columns.first ], [ "Spent", columns.first ], [ "Closing", nil ] ]
                         .map { |label, source| Table::Column.new(label: label, type: :money, source: source) })
    end

    private

    def bank_accounts = organization.bank_accounts.ordered.includes(:account)
  end
end
