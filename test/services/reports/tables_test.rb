require "test_helper"

# Every report lays itself out as a table: the page, the CSV and the PDF are
# drawn from it.
class Reports::TablesTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @north = @klass.options.find_by!(name: "North")
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @inv = @org.documents.create!(date: Date.new(2026, 3, 5), documentable: Invoice.new(client_name: "Acme", due_date: Date.new(2026, 3, 20), receivable_account: @ar),
      line_items_attributes: [ { description: "x", quantity: 1, unit_amount: 1000, account_id: @sales.id, tracking_option_ids: [ @north.id ] } ])
    create_invoice(@org, client_name: "Birch", amount: 250, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 25), due_date: Date.new(2026, 4, 24))
    create_bill(@org, vendor: "Hostco", amount: 80, category: @hosting, payable: @ap, date: Date.new(2026, 3, 8))
    @inv.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 3, 15), bank_account: @bank)
  end

  def options(params, defaults = {}) = Reports::Options.from_params(params, today: Date.new(2026, 4, 30), defaults: defaults)
  def march = options(from: "2026-03-01", to: "2026-03-31")
  def cells(table) = table.rows.map(&:cells)

  test "trial balance: code, account, type, debit and credit, with totals" do
    table = Reports::TrialBalance.new(organization: @org, options: march).to_table
    assert_equal "Trial balance", table.title
    assert_equal [ "Code", "Account", "Type", "Debit", "Credit" ], table.columns.map(&:label)
    assert_equal %i[text text text money money], table.columns.map(&:type)
    assert_includes cells(table), [ "120", "AR", "Asset", BigDecimal("850"), nil ]
    assert_includes cells(table), [ "200", "Sales", "Revenue", nil, BigDecimal("1250") ]
    assert_equal [ nil, "Totals", nil, BigDecimal("1330"), BigDecimal("1330") ], table.rows.last.cells
    assert_equal :total, table.rows.last.kind
    assert_equal @ar, table.rows.find { |r| r.cells[1] == "AR" }.account
  end

  test "trial balance without codes drops the column" do
    table = Reports::TrialBalance.new(organization: @org, options: options(from: "2026-03-01", to: "2026-03-31", show_codes: "0")).to_table
    assert_equal [ "Account", "Type", "Debit", "Credit" ], table.columns.map(&:label)
  end

  test "general ledger: opening balance, a row per posting, closing balance" do
    table = Reports::GeneralLedger.new(organization: @org, account: @ar, options: options(from: "2026-03-10", to: "2026-03-31")).to_table
    assert_equal "General ledger", table.title
    assert_equal "120 AR · Mar 10 – Mar 31, 2026", table.subtitle
    assert_equal [ "Date", "Description", "Debit", "Credit", "Balance" ], table.columns.map(&:label)
    assert_equal [ [ :note, "Opening balance", 1000 ], [ :row, nil, 600 ], [ :row, nil, 850 ], [ :total, "Closing balance", 850 ] ],
                 table.rows.map { |r| [ r.kind, (r.cells[1] unless r.kind == :row), r.cells.last.to_i ] }
    assert_equal [ Date.new(2026, 3, 15), nil, BigDecimal("400") ], table.rows[1].cells.values_at(0, 2, 3)
  end

  test "agings: a row per contact, a column per bucket, totals" do
    table = Reports::AccountsReceivableAging.new(organization: @org, options: options({ as_of: "2026-04-30" }, preset: nil)).to_table
    assert_equal "Receivables aging", table.title
    assert_equal "As of Apr 30, 2026", table.subtitle
    assert_equal [ "Customer", "Current", "1-30", "31-60", "61-90", "90+", "Total" ], table.columns.map(&:label)
    assert_equal [ "Acme", nil, nil, BigDecimal("600"), nil, nil, BigDecimal("600") ], table.rows.first.cells
    assert_equal [ "Birch", nil, BigDecimal("250"), nil, nil, nil, BigDecimal("250") ], table.rows.second.cells
    assert_equal [ "Totals", BigDecimal("0"), BigDecimal("250"), BigDecimal("600"), BigDecimal("0"), BigDecimal("0"), BigDecimal("850") ], table.rows.last.cells

    @org.settings.update!(payable_account: @ap)
    payable = Reports::AccountsPayableAging.new(organization: @org, options: options({ as_of: "2026-04-30" }, preset: nil)).to_table
    assert_equal "Payables aging", payable.title
    assert_equal "Vendor", payable.columns.first.label
    assert_equal BigDecimal("80"), payable.rows.last.cells.last
  end

  test "P&L by tracking: a column per option, unassigned and a total" do
    table = Reports::ProfitAndLossByTracking.new(organization: @org, category: @klass, options: march).to_table
    assert_equal "Profit and loss by Class", table.title
    assert_equal [ "Code", "Account", "North", "South", "Unassigned", "Total" ], table.columns.map(&:label)
    assert_equal [ [ :section, "Revenue" ], [ :row, "Sales" ], [ :subtotal, "Total revenue" ],
                   [ :section, "Expenses" ], [ :row, "Hosting" ], [ :subtotal, "Total expenses" ], [ :total, "Net income" ] ],
                 table.rows.map { |r| [ r.kind, r.cells[1] ] }
    assert_equal [ "200", "Sales", BigDecimal("1000"), nil, BigDecimal("250"), BigDecimal("1250") ], table.rows[1].cells
    assert_equal [ 1000, 0, 170, 1170 ], table.rows.last.cells.drop(2).map(&:to_i)
  end

  test "P&L by tracking on cash basis: what was paid, under the option its line carries, with a cash check figure" do
    report = Reports::ProfitAndLossByTracking.new(organization: @org, category: @klass, options: options(from: "2026-03-01", to: "2026-03-31", basis: "cash"))
    table  = report.to_table
    assert_equal "Mar 2026 · Cash basis", table.subtitle
    assert_equal [ "200", "Sales", BigDecimal("400"), nil, nil, BigDecimal("400") ], table.rows[1].cells
    assert_equal [ 400, 0, 0, 400 ], table.rows.last.cells.drop(2).map(&:to_i), "the unpaid invoice and bill are not in it"
    assert_equal BigDecimal("400"), report.ledger_net_income
  end

  test "the bare-date constructors still work" do
    assert Reports::TrialBalance.new(organization: @org).balanced?
    assert_equal BigDecimal("850"), Reports::GeneralLedger.new(organization: @org, account: @ar).closing_balance
    assert_equal BigDecimal("850"), Reports::AccountsReceivableAging.new(organization: @org, as_of: Date.new(2026, 4, 30)).grand_total
  end
end
