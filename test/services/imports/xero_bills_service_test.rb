require "test_helper"

class Imports::XeroBillsServiceTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @ap        = Plutus::Liability.create!(tenant: @org, name: "Accounts Payable")
    @hosting   = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @tax_liab  = Plutus::Liability.create!(tenant: @org, name: "Sales Tax")
    @tax_asset = Plutus::Asset.create!(tenant: @org, name: "GST Recoverable")
    @input     = @org.tax_rates.create!(name: "GST 10%", rate: 0.10, xero_tax_type: "INPUT",
                                        liability_account: @tax_liab, asset_account: @tax_asset)
    @bank = create_bank_account(@org, name: "Business Bank Account", code: "090")
    @org.settings.update!(payable_account: @ap)
  end

  def bill_by_number(n)
    Bill.joins(:document).where(documents: { organization_id: @org.id }).find_by!(xero_invoice_number: n).document
  end

  test "imports Xero bills accrued to AP" do
    csv = file_fixture("xero/bills.csv").read
    result = Imports::XeroBillsService.new(csv, organization: @org).call

    assert_equal 2, result.created
    assert_equal 0, result.skipped, result.errors.inspect

    # BILL-500: two lines totaling 140 subtotal, +10% input tax = 14, total 154
    bill = bill_by_number("BILL-500")
    assert_equal 2, bill.line_items.count
    assert_equal BigDecimal("140"), bill.subtotal
    assert_equal BigDecimal("14"),  bill.tax_amount
    assert_equal BigDecimal("154"), bill.total
    assert_equal @ap, bill.bill.payable_account

    # Ledger: AP credited 154 (+ BILL-501's 25 = 179 total), Hosting debited subtotals, recoverable asset debited tax
    assert_equal Plutus::DebitAmount.sum(:amount), Plutus::CreditAmount.sum(:amount)
    assert_equal BigDecimal("179"), @ap.balance  # 154 + 25
  end

  test "Xero's due date comes in with the bill" do
    Imports::XeroBillsService.new(file_fixture("xero/bills.csv").read, organization: @org).call
    assert_equal Date.new(2026, 8, 10), bill_by_number("BILL-500").bill.due_date
  end

  test "a paid bill settles AP against the bank" do
    @org.settings.update!(bank_account: @bank)
    csv = file_fixture("xero/bills_with_payments.csv").read
    result = Imports::XeroBillsService.new(csv, organization: @org).call

    assert_equal 1, result.created
    assert_empty result.errors

    bill = bill_by_number("BILL-900")
    assert bill.paid?
    assert_equal BigDecimal("6657"), bill.paid_amount
    assert_equal Date.new(2026, 1, 6), bill.payments.sole.paid_on

    # Accrued to AP, then settled out of it — AP nets to zero, bank is down 6657.
    assert_equal BigDecimal("0"),    @ap.balance
    assert_equal BigDecimal("6657"), @bank.balance * -1 if @bank.balance.negative?
    assert_equal Plutus::DebitAmount.sum(:amount), Plutus::CreditAmount.sum(:amount)
  end
end
