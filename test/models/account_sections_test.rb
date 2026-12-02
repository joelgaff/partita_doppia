require "test_helper"

# Where an account sits on the profit and loss, from the type Xero gave it.
class AccountSectionsTest < ActiveSupport::TestCase
  setup { @org = organizations(:one) }

  def account(klass, xero_type) = klass.new(tenant: @org, name: "x", xero_type: xero_type)

  test "every income and expense type Xero's chart can carry lands in its section" do
    { "REVENUE" => :income, "SALES" => :income, "OTHER INCOME" => :other_income, "OTHERINCOME" => :other_income }.each do |type, section|
      assert_equal section, account(Plutus::Revenue, type).report_section, type
    end
    { "DIRECT COSTS" => :cost_of_sales, "DIRECTCOSTS" => :cost_of_sales, "EXPENSE" => :operating_expense, "OVERHEADS" => :operating_expense,
      "Overhead" => :operating_expense, "DEPRECIATN" => :operating_expense, "Depreciation" => :operating_expense,
      "WAGESEXPENSE" => :operating_expense, "SUPERANNUATIONEXPENSE" => :operating_expense, "ROUNDING" => :operating_expense,
      "OTHER EXPENSE" => :other_expense }.each do |type, section|
      assert_equal section, account(Plutus::Expense, type).report_section, type
    end
  end

  test "an account made by hand follows its own type" do
    assert_equal :income, account(Plutus::Revenue, nil).report_section
    assert_equal :operating_expense, account(Plutus::Expense, nil).report_section
    assert_equal :operating_expense, account(Plutus::Expense, "SOMETHING NEW").report_section
  end

  test "a type from the wrong side of the statement is ignored" do
    assert_equal :income, account(Plutus::Revenue, "DIRECT COSTS").report_section
    assert_equal :operating_expense, account(Plutus::Expense, "OTHER INCOME").report_section
  end

  test "balance sheet accounts have no section" do
    { Plutus::Asset => %w[BANK CURRENT FIXED INVENTORY PREPAYMENT NONCURRENT], Plutus::Liability => %w[CURRLIAB TERMLIAB LIABILITY],
      Plutus::Equity => %w[EQUITY] }.each do |klass, types|
      (types + [ nil ]).each { |type| assert_nil account(klass, type).report_section, "#{klass} #{type}" }
    end
  end

  test "the sections an account may be moved between are those of its own side" do
    assert_equal({ "Income" => "REVENUE", "Other income" => "OTHER INCOME" }, account(Plutus::Revenue, nil).report_section_choices)
    assert_equal({ "Cost of goods sold" => "DIRECT COSTS", "Operating expenses" => "EXPENSE", "Other expenses" => "OTHER EXPENSE" },
                 account(Plutus::Expense, nil).report_section_choices)
    assert_empty account(Plutus::Asset, nil).report_section_choices
  end

  test "a section has a name, and the statement an order" do
    assert_equal %i[income cost_of_sales operating_expense other_income other_expense], AccountSections::SECTIONS.keys
    assert_equal "Cost of goods sold", AccountSections::SECTIONS[:cost_of_sales]
  end
end
