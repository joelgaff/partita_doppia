require "application_system_test_case"

# The browser's own word on the content security policy: nothing a real page
# loads or runs is refused by it.
class ContentSecurityPolicySystemTest < ApplicationSystemTestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Checking", code: "090")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "Accounts Receivable", code: "1200")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Timing Services", code: "4100")
    @org.settings.update!(receivable_account: @ar, bank_account: @bank)
    @contact = @org.contacts.create!(name: "Northwind Trail Series", kind: "customer")
    @invoice = create_invoice(@org, contact: @contact, amount: 5400, receivable: @ar, revenue: @sales)
    @budget  = @org.budgets.create!(name: "Overall Budget")
    @org.bank_transactions.create!(bank_account: @bank, posted_on: Date.current, amount: 5400, payee: "Northwind Trail Series", description: "ACH CREDIT")
    sign_in_as_launchpad_user(@org)
  end

  def violations = page.driver.browser.logs.get(:browser).map(&:message).grep(/Content Security Policy/i)

  test "the pages people work in load and run without the policy refusing anything" do
    [ "/", "/invoices/new", "/invoices/#{@invoice.id}", "/invoices/#{@invoice.id}/print", "/bank_transactions", "/reports",
      "/reports/profit_and_loss", "/reports/budgets/#{@budget.id}/edit", "/reports/cash_projection", "/reports/statement?contact_id=#{@contact.id}",
      "/journal_entries/new", "/settings", "/history", "/assurance" ].each do |path|
      visit path
      assert_selector "main"
      assert_empty violations, path
    end
  end

  test "the policy is live: an inline script the page did not name is refused" do
    visit "/reports"
    page.execute_script("const s = document.createElement('script'); s.textContent = 'window.__injected = true'; document.head.appendChild(s)")
    assert_nil page.evaluate_script("window.__injected")
    assert_not_empty violations
  end

  test "Print still works by its allowed handler" do
    visit "/invoices/#{@invoice.id}/print"
    page.execute_script("window.print = () => { window.__printed = true }")
    click_on "Print"
    assert page.evaluate_script("window.__printed")
    assert_empty violations
  end
end
