require "test_helper"

class Reports::SalesPurchasesTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 30)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ])
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @tax     = Plutus::Liability.create!(tenant: @org, name: "Sales tax", code: "310")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @org.settings.update!(receivable_account: @ar, payable_account: @ap)
    @rate    = @org.tax_rates.create!(name: "Sales tax 10%", rate: "0.10", liability_account: @tax)
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer")
    @birch   = @org.contacts.create!(name: "Birch", kind: "customer")
    @hostco  = @org.contacts.create!(name: "Hostco", kind: "vendor")

    @old   = create_invoice(@org, contact: @acme, amount: 300, receivable: @ar, revenue: @sales, date: Date.new(2026, 2, 10), due_date: Date.new(2026, 3, 12))
    @part  = @org.documents.create!(date: Date.new(2026, 3, 5), contact: @acme, reference: "PO-9", documentable: Invoice.new(due_date: Date.new(2026, 4, 4), receivable_account: @ar),
      line_items_attributes: [ { description: "Timing", quantity: 2, unit_amount: 400, account_id: @sales.id, tax_rate_id: @rate.id, tracking_option_ids: [ @klass.options.first.id ] },
                               { description: "Travel", quantity: 1, unit_amount: 200, account_id: @sales.id } ])
    @part.payments.create!(organization: @org, amount: 500, paid_on: Date.new(2026, 3, 20), bank_account: @bank)
    @paid  = create_invoice(@org, contact: @birch, amount: 150, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 8))
    @paid.payments.create!(organization: @org, amount: 150, paid_on: Date.new(2026, 3, 9), bank_account: @bank)
    @draft = create_invoice(@org, contact: @birch, amount: 70, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 9), state: "draft")
    @void  = create_invoice(@org, contact: @birch, amount: 60, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 10)).tap(&:void!)
    @bill  = create_bill(@org, contact: @hostco, vendor: "Hostco", amount: 80, category: @hosting, payable: @ap, date: Date.new(2026, 3, 11))
    @spend = create_expense(@org, contact: @hostco, vendor: "Hostco", amount: 45, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 14))
  end

  # ── Registers ──

  test "the invoice summary lists the period's invoices with status, total, paid and due" do
    table = register(:invoice).to_table
    assert_equal "Invoice summary", table.title
    assert_equal [ "Invoice", "Contact", "Date", "Due", "Reference", "Status", "Total", "Paid", "Outstanding" ], table.columns.map(&:label)
    assert_equal [ @part, @paid, @draft, @void ], table.rows.filter_map(&:record)
    assert_equal [ @part.label, "Acme", Date.new(2026, 3, 5), Date.new(2026, 4, 4), "PO-9", "Awaiting payment", BigDecimal("1080"), BigDecimal("500"), BigDecimal("580") ], table.rows.first.cells
    assert_equal %w[Paid Draft Voided], table.rows[1..3].map { |r| r.cells[5] }
    assert_equal [ 1230, 650, 580 ], table.rows.last.cells.last(3).map(&:to_i), "drafts and voided invoices are listed but not added up"
  end

  test "status and contact narrow the register" do
    assert_equal [ @part ],  register(:invoice, status: "awaiting").documents
    assert_equal [ @paid ],  register(:invoice, status: "paid").documents
    assert_equal [ @draft ], register(:invoice, status: "draft").documents
    assert_equal [ @void ],  register(:invoice, status: "voided").documents
    assert_equal [ @paid, @draft, @void ], register(:invoice, contact_id: @birch.id.to_s).documents
    assert_equal [ @bill ], register(:bill).documents
    assert_equal "Bill summary", register(:bill).title
  end

  test "the detail is a row a line, and its amounts add up to the summary's totals" do
    table = register(:invoice, detail: true, status: "awaiting").to_table
    assert_equal [ "Invoice", "Contact", "Date", "Description", "Quantity", "Unit price", "Account", "Tax rate", "Tracking", "Tax", "Amount" ], table.columns.map(&:label)
    assert_equal [ @part.label, "Acme", Date.new(2026, 3, 5), "Timing", "2", BigDecimal("400"), "200 Sales", "Sales tax 10%", "North", BigDecimal("80"), BigDecimal("880") ], table.rows.first.cells
    assert_equal BigDecimal("1080"), table.rows.last.cells.last
    assert_equal register(:invoice, status: "awaiting").to_table.rows.last.cells[6], table.rows.last.cells.last
  end

  # ── Contact activity ──

  test "customer activity opens with what was owed, lists invoices and payments, and closes on what aging says" do
    report = activity(:receivable)
    acme   = report.blocks.find { |b| b.name == "Acme" }

    assert_equal BigDecimal("300"), acme.opening
    assert_equal [ [ "Invoice", 1080, 1380 ], [ "Payment", -500, 880 ] ], acme.lines.map { |l| [ l.kind, l.amount.to_i, l.balance.to_i ] }
    assert_equal BigDecimal("880"), acme.closing
    aging = Reports::AccountsReceivableAging.new(organization: @org, as_of: Date.new(2026, 3, 31))
    report.blocks.each { |b| assert_equal aging.rows.find { |r| r.contact_name == b.name }&.total || 0, b.closing, b.name }
    assert_equal [ "Acme", "Birch" ], report.blocks.map(&:name)

    table = report.to_table
    assert_equal "Customer invoice activity", table.title
    assert_equal %i[section note row row subtotal], table.rows.first(5).map(&:kind)
    assert_equal BigDecimal("880"), table.rows.last.cells.last
  end

  test "supplier activity is the mirror, and one contact can be asked for" do
    report = activity(:payable)
    assert_equal "Supplier bill activity", report.title
    assert_equal [ [ "Hostco", 0, 80 ] ], report.blocks.map { |b| [ b.name, b.opening.to_i, b.closing.to_i ] }
    assert_equal [ "Birch" ], activity(:receivable, contact_id: @birch.id.to_s).blocks.map(&:name)
  end

  # ── Contact transactions ──

  test "contact transactions is everything with one contact in the period, totalled by kind" do
    table = Reports::ContactTransactions.new(organization: @org, contact: @hostco, options: march).to_table
    assert_equal "Contact transactions", table.title
    assert_equal "Hostco · Mar 2026", table.subtitle
    assert_equal [ "Bills", "Expenses" ], table.sections
    assert_equal [ [ @bill, 80 ], [ @spend, 45 ] ], table.rows.select(&:record).map { |r| [ r.record, r.cells.last.to_i ] }

    acme = Reports::ContactTransactions.new(organization: @org, contact: @acme, options: march).to_table
    assert_equal [ "Invoices", "Payments received" ], acme.sections
    assert_equal [ 1080, 500 ], acme.rows.select { |r| r.kind == :subtotal }.map { |r| r.cells.last.to_i }
  end

  # ── Income and expenses by contact ──

  test "income and expenses by contact add up to the profit and loss" do
    report = Reports::IncomeExpenseByContact.new(organization: @org, options: march)
    table  = report.to_table
    assert_equal [ "Contact", "Income", "Expenses", "Net" ], table.columns.map(&:label)
    assert_equal [ [ "Acme", 1000, 0, 1000 ], [ "Birch", 150, 0, 150 ], [ "Hostco", 0, 125, -125 ], [ "Totals", 1150, 125, 1025 ] ],
                 table.rows.map { |r| [ r.cells.first, *r.cells.drop(1).map(&:to_i) ] }
    pnl = Reports::ProfitAndLoss.new(organization: @org, options: march)
    assert_equal [ pnl.total_revenue, pnl.total_expenses, pnl.net_income ], table.rows.last.cells.drop(1)

    cash = Reports::IncomeExpenseByContact.new(organization: @org, options: options(from: "2026-03-01", to: "2026-03-31", basis: "cash")).to_table
    assert_equal [ "Acme", 462, 0, 462 ], [ cash.rows.first.cells.first, *cash.rows.first.cells.drop(1).map(&:to_i) ]
    assert_equal "Mar 2026 · Cash basis", cash.subtitle
  end

  # ── Billable expenses outstanding ──

  test "billable expenses outstanding lists flagged costs not yet on an invoice, by customer" do
    flagged = create_expense(@org, contact: @hostco, vendor: "Hostco", amount: 90, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 16), billable_to: @acme)
    billed  = create_expense(@org, contact: @hostco, vendor: "Hostco", amount: 30, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 17), billable_to: @acme)
    @org.documents.create!(date: Date.new(2026, 3, 20), contact: @acme, state: "draft", documentable: Invoice.new(due_date: Date.new(2026, 4, 19), receivable_account: @ar),
      line_items_attributes: [ { description: "Rebill", quantity: 1, unit_amount: 30, account_id: @sales.id, rebills_document_id: billed.id } ])

    report = Reports::BillableExpensesOutstanding.new(organization: @org, options: options({}))
    table  = report.to_table
    assert_equal "Billable expenses outstanding", table.title
    assert_equal [ flagged ], table.rows.filter_map(&:record)
    assert_equal [ "Acme" ], table.sections
    assert_equal [ Date.new(2026, 3, 16), "Hostco", flagged.label, BigDecimal("90") ], table.rows.find(&:record).cells
    assert_equal BigDecimal("90"), table.rows.last.cells.last
    assert_equal [ [ @acme, BigDecimal("90") ] ], report.customers.map { |c| [ c.contact, c.total ] }
  end

  private

  def options(params) = Reports::Options.from_params(params, today: TODAY)
  def march = options(from: "2026-03-01", to: "2026-03-31")
  def register(kind, detail: false, status: nil, **params)
    Reports::DocumentRegister.new(organization: @org, kind: kind, detail: detail, status: status, options: options({ from: "2026-03-01", to: "2026-03-31" }.merge(params)))
  end
  def activity(side, **params) = Reports::ContactActivity.new(organization: @org, side: side, options: options({ from: "2026-03-01", to: "2026-03-31" }.merge(params)))
end
