require "test_helper"

# An income or expense account's edit form says which section of the profit and
# loss it prints under, and can move it to another on the same side.
class AccountReportSectionTest < ActionDispatch::IntegrationTest
  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    @freight = Plutus::Expense.create!(tenant: @org, name: "Freight", code: "6100")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "4100", xero_type: "REVENUE")
    @plant   = Plutus::Asset.create!(tenant: @org, name: "Plant", code: "1500")
  end

  test "an expense account's form offers the expense sections, with its own chosen" do
    get edit_account_path(@freight)
    assert_select "select[name='account[xero_type]']" do
      assert_select "option", 3
      assert_select "option[selected][value=EXPENSE]", text: "Operating expenses"
      assert_select "option[value='DIRECT COSTS']", text: "Cost of goods sold"
      assert_select "option[value='OTHER EXPENSE']", text: "Other expenses"
    end
  end

  test "a revenue account's form offers the income sections" do
    get edit_account_path(@sales)
    assert_select "select[name='account[xero_type]'] option", 2
    assert_select "select[name='account[xero_type]'] option[selected][value=REVENUE]", text: "Income"
  end

  test "a balance sheet account's form has no section" do
    get edit_account_path(@plant)
    assert_select "select[name='account[xero_type]']", 0
  end

  test "choosing a section moves the account on the profit and loss" do
    patch account_path(@freight), params: { account: { name: "Freight", code: "6100", xero_type: "DIRECT COSTS" } }
    assert_redirected_to accounts_path
    assert_equal :cost_of_sales, @freight.reload.report_section
  end

  test "a section from the other side, or a type made up, is not taken" do
    patch account_path(@freight), params: { account: { name: "Freight", xero_type: "OTHER INCOME" } }
    assert_nil @freight.reload.xero_type
    patch account_path(@plant), params: { account: { name: "Plant", xero_type: "DIRECT COSTS" } }
    assert_nil @plant.reload.xero_type
  end

  test "saving without touching the section keeps the type an import gave" do
    @freight.update!(xero_type: "OVERHEADS")
    get edit_account_path(@freight)
    assert_select "select[name='account[xero_type]'] option[selected][value=EXPENSE]"
    patch account_path(@freight), params: { account: { name: "Freight costs", xero_type: "EXPENSE" } }
    assert_equal "OVERHEADS", @freight.reload.xero_type, "the same section: Xero's own type stays"
  end
end
