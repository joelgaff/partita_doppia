module Reports
  # Income, expenses and the net of the two for each contact over a period,
  # read from document and journal lines (a journal has no contact). On cash
  # basis the lines are the ones money moved for. The totals are the profit
  # and loss's.
  class IncomeExpenseByContact < BaseReport
    def self.offers = %i[basis decimals]

    def title = "Income and expenses by contact"

    def to_table
      sums = Hash.new { |h, k| h[k] = [ BigDecimal("0"), BigDecimal("0") ] }
      (cash? ? CashBasisSource : LineSource).new(organization: organization, period: period).each do |line|
        case line.account.type
        when "Plutus::Revenue" then sums[line.contact_id][0] += line.amount
        when "Plutus::Expense" then sums[line.contact_id][1] += line.amount
        end
      end
      names = organization.contacts.where(id: sums.keys.compact).pluck(:id, :name).to_h
      rows  = sums.map { |id, (income, expenses)| [ names[id] || "No contact", income, expenses, income - expenses ] }
                  .sort_by { |name, *| [ name == "No contact" ? 1 : 0, name.downcase ] }
      totals = (1..3).map { |i| rows.sum(BigDecimal("0")) { |r| r[i] } }
      Table.new(title: title, subtitle: heading,
                rows: rows.map { |cells| Table::Row.new(kind: :row, cells: cells) } + [ Table::Row.new(kind: :total, cells: [ "Totals", *totals ]) ],
                columns: [ Table::Column.new(label: "Contact", type: :text) ] + %w[Income Expenses Net].map { |l| Table::Column.new(label: l, type: :money) })
    end
  end
end
