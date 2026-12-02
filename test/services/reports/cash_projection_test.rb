require "test_helper"

class Reports::CashProjectionTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 4, 20)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Checking", code: "100")
    @savings = create_bank_account(@org, name: "Savings", code: "101", kind: "savings")
    @card    = create_bank_account(@org, name: "Rewards Card", code: "210", kind: "credit_card")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @equity  = Plutus::Equity.create!(tenant: @org, name: "Capital", code: "900")
    @org.settings.update!(receivable_account: @ar, payable_account: @ap)
    [ [ @bank, 3000 ], [ @savings, 1000 ] ].each do |bank, amount|
      @org.documents.create!(date: TODAY - 90, documentable: JournalEntry.new(narrative: "Opening",
        lines_attributes: [ { account_id: bank.account.id, debit_amount: amount, credit_amount: 0 }, { account_id: @equity.id, debit_amount: 0, credit_amount: amount } ]))
    end

    @overdue = create_invoice(@org, client_name: "Acme", amount: 800, receivable: @ar, revenue: @sales, date: TODAY - 60, due_date: TODAY - 30)
    @overdue.payments.create!(organization: @org, amount: 300, paid_on: TODAY - 10, bank_account: @bank)       # 500 still owed
    @soon    = create_invoice(@org, client_name: "Birch", amount: 400, receivable: @ar, revenue: @sales, date: TODAY - 5, due_date: TODAY + 3)
    @later   = create_invoice(@org, client_name: "Cedar", amount: 999, receivable: @ar, revenue: @sales, date: TODAY, due_date: TODAY + 45)
    @bill    = create_bill(@org, vendor: "Hostco", amount: 250, category: @hosting, payable: @ap, date: TODAY - 20)   # due in 10 days
    create_invoice(@org, client_name: "Draft", amount: 5000, receivable: @ar, revenue: @sales, date: TODAY, due_date: TODAY + 2, state: "draft")
    create_invoice(@org, client_name: "Void", amount: 6000, receivable: @ar, revenue: @sales, date: TODAY, due_date: TODAY + 2).void!
  end

  def projection(**opts) = Reports::CashProjection.new(organization: @org, today: TODAY, **opts)

  test "it starts from the bank accounts' balance and lands what is owed and owing on the day each is due" do
    p = projection(days: 30)

    assert_equal BigDecimal("4300"), p.starting_balance, "checking and savings; a card is not cash"
    assert_equal [ [ @overdue, TODAY, 500 ], [ @soon, TODAY + 3, 400 ], [ @bill, TODAY + 10, -250 ] ], p.items.map { |i| [ i.document, i.date, i.amount.to_i ] }
    assert_equal [ 900, 250, 4950 ], [ p.owed_to_you, p.to_pay, p.ending_balance ].map(&:to_i)
    assert_equal 31, p.series.size
    assert_equal [ TODAY, BigDecimal("4800") ], p.series.first, "what is overdue is expected today"
    assert_equal BigDecimal("5200"), p.series[3].last
    assert_equal BigDecimal("4950"), p.series.last.last
  end

  test "weeks list what falls in each" do
    weeks = projection(days: 30).weeks
    assert_equal [ TODAY, TODAY + 7, TODAY + 14, TODAY + 21, TODAY + 28 ], weeks.map(&:from)
    assert_equal [ [ @overdue, @soon ], [ @bill ], [], [], [] ], weeks.map { |w| w.items.map(&:document) }
    assert_equal [ [ 900, 0, 5200 ], [ 0, 250, 4950 ] ], weeks.first(2).map { |w| [ w.incoming.to_i, w.outgoing.to_i, w.closing.to_i ] }
  end

  test "the horizon and the bank accounts can be chosen" do
    assert_equal [ @overdue, @soon ], projection(days: 7).items.map(&:document)
    assert_equal [ @overdue, @soon, @bill, @later ], projection(days: 60).items.map(&:document)
    assert_equal 30, projection(days: 13).days, "anything but 7, 30 or 60 is 30"
    assert_equal BigDecimal("3300"), projection(bank_account_ids: [ @bank.id ]).starting_balance, "the opening 3,000 and the 300 received"
    assert_equal BigDecimal("4300"), projection(bank_account_ids: [ 0 ]).starting_balance, "none of ours chosen: all of them"
  end

  test "a recurring invoice adds the runs that fall due inside the horizon" do
    recurring = @org.recurring_invoices.create!(client_name: "Dune", frequency: "weekly", interval: 2, next_run_on: TODAY + 4, net_days: 7, receivable_account: @ar,
      line_items_attributes: [ { description: "Retainer", quantity: 1, unit_amount: 100, account_id: @sales.id } ])

    upcoming = projection(days: 30).items.select { |i| i.document == recurring }
    assert_equal [ [ TODAY + 11, 100 ], [ TODAY + 25, 100 ] ], upcoming.map { |i| [ i.date, i.amount.to_i ] }
    assert_equal "Recurring invoice · Dune", upcoming.first.label

    recurring.update!(active: false)
    assert_empty projection(days: 30).items.select { |i| i.document == recurring }
  end
end
