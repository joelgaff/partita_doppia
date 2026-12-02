module Reports
  # Every account with something in it: its balance when the period opened,
  # the period's debits and credits, the net movement and the closing balance,
  # grouped by kind of account. Balances read the way each account does (a
  # debit takes a liability, equity or revenue account down).
  class GeneralLedgerSummary < BaseReport
    GROUPS = { "Plutus::Asset" => "Assets", "Plutus::Liability" => "Liabilities", "Plutus::Equity" => "Equity",
               "Plutus::Revenue" => "Revenue", "Plutus::Expense" => "Expenses" }.freeze

    def self.offers   = %i[zero_rows show_codes decimals]
    def self.sections = GROUPS.values

    def title = "General ledger summary"

    def to_table
      accounts = accounts_scope.order(:code, :name).group_by(&:type)
      shown    = ->(a) { options.zero_rows || opening(a).nonzero? || sides(period)[a.id].any?(&:nonzero?) }
      rows = GROUPS.flat_map do |type, heading|
        group = (accounts[type] || []).select(&shown)
        next [] if group.empty?
        [ Table::Row.new(kind: :section, cells: lead(nil, heading) + Array.new(5)), *group.map { |a| row_for(a) } ]
      end
      totals = sides(period).values.transpose.map(&:sum).presence || [ BigDecimal("0"), BigDecimal("0") ]
      Table.new(title: title, subtitle: heading, rows: rows + [ Table::Row.new(kind: :total, cells: lead(nil, "Totals") + [ nil, *totals, nil, nil ]) ],
                columns: lead_columns + [ [ "Opening", nil ], [ "Debit", columns.first ], [ "Credit", columns.first ], [ "Net movement", columns.first ], [ "Closing", nil ] ]
                         .map { |label, source| Table::Column.new(label: label, type: :money, source: source) })
    end

    private

    def opening(account) = before(period) ? balances(before(period))[account.id] : BigDecimal("0")

    def row_for(account)
      debits, credits = sides(period)[account.id]
      net = balances(period)[account.id]
      Table::Row.new(kind: :row, account: account, cells: lead(account.code, account.name) + [ opening(account), debits, credits, net, opening(account) + net ])
    end
  end
end
