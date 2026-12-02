require "test_helper"
require "csv"

class SalesPurchasesPagesTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank", code: "100")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "400")
    @org.settings.update!(receivable_account: @ar, payable_account: @ap)
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer", email: "ap@acme.example")
    @hostco  = @org.contacts.create!(name: "Hostco", kind: "vendor")
    @invoice = create_invoice(@org, contact: @acme, amount: 1000, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 5), due_date: Date.new(2026, 4, 4))
    @invoice.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 3, 20), bank_account: @bank)
    @bill    = create_bill(@org, contact: @hostco, vendor: "Hostco", amount: 80, category: @hosting, payable: @ap, date: Date.new(2026, 3, 11))
    @cost    = create_expense(@org, contact: @hostco, vendor: "Hostco", amount: 90, category: @hosting, bank_account: @bank, date: Date.new(2026, 3, 16), billable_to: @acme)
    Current.reset
  end

  def frame = "turbo-frame##{dom_id(@org, :report)}"
  def march = { from: "2026-03-01", to: "2026-03-31" }

  test "Reports links to each sales and purchases report" do
    get reports_path
    [ reports_invoice_register_path, reports_bill_register_path, reports_customer_activity_path, reports_supplier_activity_path,
      reports_income_expense_by_contact_path, reports_billable_expenses_outstanding_path, reports_contact_transactions_path ].each { |path| assert_select "main a[href=?]", path }
  end

  test "aging takes detail, what to age by and the bucket width from the toolbar" do
    get reports_accounts_receivable_aging_path(as_of: "2026-04-30")
    assert_select "form.report-toolbar" do
      assert_select "input[type=checkbox][name=detail]:not([checked])"
      assert_select "select[name=age_by] option[value=date]"
      assert_select "select[name=days] option[selected][value='30']"
    end
    assert_select "#{frame} th", text: "1-30"

    get reports_accounts_receivable_aging_path(as_of: "2026-04-30", detail: "1", days: "14")
    assert_select "input[type=checkbox][name=detail][checked]"
    assert_select "#{frame} td a[href=?]", invoice_path(@invoice)
    assert_select "#{frame} td", text: "15-28"
    assert_select "#{frame} a[href=?]", reports_accounts_receivable_aging_path(to: "2026-04-30", detail: "1", days: "14", format: :csv)

    get reports_accounts_payable_aging_path(as_of: "2026-04-30", detail: "1")
    assert_select "#{frame} td a[href=?]", bill_path(@bill)
  end

  test "the invoice and bill registers filter by status and contact, list lines on request, and export" do
    get reports_invoice_register_path(march)
    assert_select "form.report-toolbar" do
      assert_select "select[name=status] option[value=awaiting]", text: "Awaiting payment"
      assert_select "select[name=contact_id] option[value=?]", @acme.id.to_s, text: "Acme"
      assert_select "input[type=checkbox][name=detail]"
    end
    assert_select "#{frame} .report-head", text: /Invoice summary/
    assert_select "#{frame} td a[href=?]", invoice_path(@invoice)
    assert_select "#{frame} td", text: "Awaiting payment"

    get reports_invoice_register_path(march.merge(status: "paid"))
    assert_select "#{frame} td a[href=?]", invoice_path(@invoice), count: 0

    get reports_invoice_register_path(march.merge(detail: "1", format: :csv))
    rows = CSV.parse(response.body)
    assert_equal "Unit price", rows.first[5]
    assert_equal [ "Services rendered", "1", "1000.00" ], rows[1].values_at(3, 4, 5)

    get reports_bill_register_path(march.merge(contact_id: @hostco.id))
    assert_select "#{frame} .report-head", text: /Bill summary/
    assert_select "#{frame} td a[href=?]", bill_path(@bill)
  end

  test "customer and supplier activity, income by contact and billable outstanding have pages" do
    get reports_customer_activity_path(march)
    assert_select "#{frame} tr.section td", text: "Acme"
    assert_select "#{frame} td.num", text: "$600.00", minimum: 1
    assert_select "#{frame} a[href=?]", reports_statement_path(contact_id: @acme.id, from: "2026-03-01", to: "2026-03-31"), text: /Statement/

    get reports_supplier_activity_path(march)
    assert_select "#{frame} .report-head", text: /Supplier bill activity/

    get reports_income_expense_by_contact_path(march)
    assert_select "form.report-toolbar select[name=basis]"
    assert_select "#{frame} td", text: "Acme"

    get reports_billable_expenses_outstanding_path
    assert_select "#{frame} tr.section td", text: "Acme"
    assert_select "#{frame} td a[href=?]", expense_path(@cost)
    assert_select "#{frame} a[href=?]", new_invoice_path(contact_id: @acme.id), text: /Invoice Acme/
  end

  test "contact transactions is reached from the contact's page" do
    get contact_path(@hostco)
    assert_select "a[href=?]", reports_contact_transactions_path(contact_id: @hostco.id)
    get reports_contact_transactions_path(contact_id: @hostco.id, from: "2026-03-01", to: "2026-03-31")
    assert_select "#{frame} .report-head", text: /Hostco/
    assert_select "#{frame} tr.section td", text: "Bills"
    get reports_contact_transactions_path(format: :pdf)
    assert_equal "application/pdf", response.media_type
  end

  test "each can be saved with what it was narrowed to" do
    post reports_saved_reports_path, params: { saved_report: { report_type: "invoice_register", name: "Unpaid invoices" },
                                                options: { preset: "this_financial_year", status: "awaiting", detail: "1" } }
    saved = @org.saved_reports.find_by!(name: "Unpaid invoices")
    assert_redirected_to reports_invoice_register_path(preset: "this_financial_year", status: "awaiting", detail: "1", saved: saved.id)
    %w[bill_register customer_activity supplier_activity contact_transactions income_expense_by_contact billable_expenses_outstanding].each { |t| assert SavedReport::TYPES.key?(t), t }
  end
end
