require "test_helper"

class Reports::AgingTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @ar    = Plutus::Asset.create!(tenant: @org, name: "AR")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @ap    = Plutus::Liability.create!(tenant: @org, name: "AP")
    @host  = Plutus::Expense.create!(tenant: @org, name: "Hosting")
    @org.settings.update!(payable_account: @ap)
  end

  test "AR aging buckets outstanding invoices by days past due" do
    # today
    create_invoice(@org, client_name: "Alice", amount: 100, due_date: Date.current + 10, receivable: @ar, revenue: @sales)
    # 15 days past due
    create_invoice(@org, client_name: "Bob",   amount: 200, due_date: Date.current - 15, receivable: @ar, revenue: @sales)
    # 45 days past due (Alice again — grouped by customer name)
    create_invoice(@org, client_name: "Alice", amount: 300, due_date: Date.current - 45, receivable: @ar, revenue: @sales)

    r = Reports::AccountsReceivableAging.new(organization: @org)
    alice = r.rows.find { |x| x.contact_name == "Alice" }
    bob   = r.rows.find { |x| x.contact_name == "Bob" }

    assert_equal BigDecimal("100"), alice.buckets["Current"]
    assert_equal BigDecimal("300"), alice.buckets["31-60"]
    assert_equal BigDecimal("400"), alice.total
    assert_equal BigDecimal("200"), bob.buckets["1-30"]

    assert_equal BigDecimal("100"), r.totals_by_bucket["Current"]
    assert_equal BigDecimal("600"), r.grand_total
  end

  test "AP aging goes by each bill's own due date" do
    create_bill(@org, vendor: "DO",  amount: 20, category: @host, payable: @ap, date: Date.current - 50)                                   # due 20 days ago by default
    bill = create_bill(@org, vendor: "AWS", amount: 45, category: @host, payable: @ap, date: Date.current - 50)
    bill.bill.update!(due_date: Date.current + 10)                                                                                        # long terms: not due yet

    r = Reports::AccountsPayableAging.new(organization: @org)
    assert_equal BigDecimal("20"), r.totals_by_bucket["1-30"]
    assert_equal BigDecimal("45"), r.totals_by_bucket["Current"]
  end

  test "AP aging buckets outstanding bills" do
    create_bill(@org, vendor: "DO",  amount: 20, category: @host, payable: @ap)                            # Current (due today+30)
    create_bill(@org, vendor: "AWS", amount: 45, category: @host, payable: @ap, date: Date.current - 60)   # ~30 days past

    r = Reports::AccountsPayableAging.new(organization: @org)
    assert_equal BigDecimal("65"), r.grand_total
  end

  # ── Detail, age by, bucket width, as at a date ──

  def aged(klass = Reports::AccountsReceivableAging, as_of: "2026-04-30", **settings)
    klass.new(organization: @org, options: Reports::Options.from_params({ as_of: as_of }.merge(settings.transform_values(&:to_s)), defaults: { preset: nil }))
  end

  def three_invoices
    @a = create_invoice(@org, client_name: "Alice", amount: 100, date: Date.new(2026, 4, 1),  due_date: Date.new(2026, 5, 1),  receivable: @ar, revenue: @sales, reference: "PO-1")
    @b = create_invoice(@org, client_name: "Alice", amount: 300, date: Date.new(2026, 2, 1),  due_date: Date.new(2026, 3, 10), receivable: @ar, revenue: @sales)
    @c = create_invoice(@org, client_name: "Bob",   amount: 200, date: Date.new(2026, 3, 20), due_date: Date.new(2026, 4, 12), receivable: @ar, revenue: @sales)
    @bank = create_bank_account(@org, name: "Bank")
    @b.payments.create!(organization: @org, amount: 50, paid_on: Date.new(2026, 4, 20), bank_account: @bank)
  end

  test "the detail lists each outstanding invoice under its customer, and its buckets total what the summary's do" do
    three_invoices
    summary, detail = aged, aged(detail: 1)

    assert_equal summary.totals_by_bucket, detail.totals_by_bucket
    assert_equal({ "Current" => 100, "1-30" => 200, "31-60" => 250, "61-90" => 0, "90+" => 0 }, summary.totals_by_bucket.transform_values(&:to_i))
    table = detail.to_table
    assert_equal [ "Invoice", "Date", "Due", "Reference", "Total", "Paid", "Outstanding", "Age" ], table.columns.map(&:label)
    assert_equal [ "Alice", "Bob" ], table.sections
    assert_equal [ @b.label, Date.new(2026, 2, 1), Date.new(2026, 3, 10), nil, BigDecimal("300"), BigDecimal("50"), BigDecimal("250"), "31-60" ], table.rows.find { |r| r.record == @b }.cells
    assert_equal BigDecimal("550"), table.rows.last.cells[6]
    assert_equal %i[section row row subtotal section row subtotal total], table.rows.map(&:kind)
  end

  test "it is as at the date: later invoices and later payments are not in it" do
    three_invoices
    march = aged(as_of: "2026-03-31")
    assert_equal BigDecimal("500"), march.grand_total, "April's invoice is not there yet and April's payment has not come"
    assert_equal BigDecimal("300"), march.rows.find { |r| r.contact_name == "Alice" }.total
  end

  test "ageing by invoice date instead of due date moves an invoice between buckets" do
    three_invoices
    assert_equal "Current", aged.entries.find { |e| e.document == @a }.bucket
    assert_equal "1-30",    aged(age_by: "date").entries.find { |e| e.document == @a }.bucket
    assert_equal "Apr 30, 2026 · by invoice date", aged(age_by: "date").subtitle.sub("As of ", "")
  end

  test "buckets can be a number of days wide" do
    three_invoices
    weekly = aged(days: 14)
    assert_equal [ "Current", "1-14", "15-28", "29-42", "42+" ], weekly.buckets
    assert_equal "15-28", weekly.entries.find { |e| e.document == @c }.bucket
    assert_equal [ "Current", "1-30", "31-60", "61-90", "90+" ], aged(days: 999).buckets, "an odd width falls back to thirty"
  end

  test "payables have the same detail, by each bill's due date" do
    bill = create_bill(@org, vendor: "Hostco", amount: 80, category: @host, payable: @ap, date: Date.new(2026, 3, 1))
    table = aged(Reports::AccountsPayableAging, detail: 1).to_table
    assert_equal "Bill", table.columns.first.label
    assert_equal [ Date.new(2026, 3, 31), "1-30" ], table.rows.find { |r| r.record == bill }.cells.values_at(2, 7)
  end
end
