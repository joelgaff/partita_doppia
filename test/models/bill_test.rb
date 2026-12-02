require "test_helper"

class BillTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @hosting = Plutus::Expense.create!(tenant: @org,   name: "Hosting")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "Accounts Payable")
  end

  test "a bill accrues to the payable account: DR expense / CR AP" do
    create_bill(@org, vendor: "AWS", amount: 45, category: @hosting, payable: @ap)
    assert_equal BigDecimal("45"), @hosting.balance
    assert_equal BigDecimal("45"), @ap.balance
  end

  test "requires a vendor and a liability payable account" do
    doc = @org.documents.build(date: Date.current, documentable: Bill.new(payable_account: @ap),
                               line_items_attributes: [ { description: "x", quantity: 1, unit_amount: 1, account_id: @hosting.id } ])
    assert_not doc.valid?
    assert doc.errors.full_messages.any? { |m| m =~ /vendor/i }
    assert_raises(ActiveRecord::AssociationTypeMismatch) { Bill.new(payable_account: @hosting) }
  end

  test "a bill is due thirty days after its date unless it says otherwise" do
    org = organizations(:one)
    Current.organization = org
    ap   = Plutus::Liability.create!(tenant: org, name: "AP due")
    cost = Plutus::Expense.create!(tenant: org, name: "Cost due")
    bill = create_bill(org, vendor: "Hostco", amount: 10, category: cost, payable: ap, date: Date.new(2026, 3, 1))
    assert_equal Date.new(2026, 3, 31), bill.bill.due_date

    own = org.documents.create!(date: Date.new(2026, 3, 1), documentable: Bill.new(vendor: "Hostco", payable_account: ap, due_date: Date.new(2026, 3, 15)),
                                line_items_attributes: [ { description: "x", quantity: 1, unit_amount: 10, account_id: cost.id } ])
    assert_equal Date.new(2026, 3, 15), own.bill.due_date
  end
end
