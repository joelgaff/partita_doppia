require "test_helper"
require "csv"

class HistoryAndAssuranceTest < ActionDispatch::IntegrationTest
  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    @ana = @org.users.create!(email_address: "ana@example.test", name: "Ana")
    Current.organization = @org
    Current.user = @ana
    @bank  = create_bank_account(@org, name: "Checking")
    @ar    = Plutus::Asset.create!(tenant: @org, name: "AR")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    AuditEvent.delete_all
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer", email: "a@acme.example")
    @acme.update!(email: "b@acme.example", tax_number: "12-3456789")
    @invoice = create_invoice(@org, contact: @acme, amount: 500, receivable: @ar, revenue: @sales)
    @invoice.payments.create!(organization: @org, amount: 100, paid_on: Date.current, bank_account: @bank)
    @invoice.update_and_repost!(reference: "PO-1")                      # edited after it was paid
    @clean = create_invoice(@org, contact: @acme, amount: 70, receivable: @ar, revenue: @sales)
    @clean.update_and_repost!(reference: "PO-2")                        # edited, never paid
    @bank.update!(last_four: "4321")
    Current.reset
  end

  test "History lists what happened, newest first, with who and what changed" do
    get history_path
    assert_response :success
    assert_select "title", text: /\AHistory/
    assert_select "table tbody tr", AuditEvent.count
    assert_select "tbody tr", text: /Checking.*last four: \(empty\) → 4321/m
    assert_select "td", text: /email: a@acme\.example → b@acme\.example/
    assert_select "td", text: /tax number changed/
    assert_no_match(/3456789/, response.body)
    assert_select "td", text: "Ana (ana@example.test)", minimum: 3
    assert_select "td a[href=?]", invoice_path(@invoice)
    assert_select "td a[href=?]", contact_path(@acme)
  end

  test "a change nobody was signed in for is marked automatic" do
    Current.organization = @org
    @org.contacts.create!(name: "From a job", kind: "customer")     # no Current.user: a background job
    Current.reset
    get history_path(kind: "Contact")
    assert_select "tbody tr", text: /Automatic.*From a job/m
  end

  test "History narrows by person, kind and dates, and exports" do
    get history_path(kind: "Contact")
    assert_select "table tbody tr", 2
    assert_select "select[name=kind] option[selected][value=Contact]", text: "Contacts"
    get history_path(user_id: 0)
    assert_select "table tbody tr", AuditEvent.count, "an unknown person narrows nothing"
    get history_path(from: (Date.current + 1).iso8601)
    assert_select "table tbody tr td", text: /Nothing/

    get history_path(kind: "Contact", format: :csv)
    rows = CSV.parse(response.body)
    assert_equal [ "When", "Who", "Kind", "What", "Action", "Changes" ], rows.first
    assert_equal 3, rows.size
    assert_equal [ "Ana (ana@example.test)", "Contacts", "Acme", "created" ], rows.last.values_at(1, 2, 3, 4)
  end

  test "another organisation's history is never shown" do
    other = Organization.create!(name: "Elsewhere")
    AuditEvent.create!(organization: other, subject_type: "Contact", subject_label: "Theirs", action: "created")
    Organization.where.not(id: @org.id).each { |o| o.audit_events.delete_all; o.destroy }   # sign-in keeps one organisation
    get history_path
    assert_no_match(/Theirs/, response.body)
  end

  test "Assurance shows who was active, and what changed about bank accounts and contacts" do
    get assurance_path
    assert_response :success
    assert_select "nav.assurance-tabs a", 4
    assert_select ".activity-user", text: /Ana/
    assert_select ".activity-grid .activity-day[data-count]", minimum: 1
    assert_equal 371, css_select(".activity-grid").first.css(".activity-day").size, "53 weeks of days for each person"

    get assurance_path(tab: "bank")
    assert_select "table tbody tr", 1      # its last four changed
    assert_select "td", text: /last four: \(empty\) → 4321/
    get assurance_path(tab: "contacts")
    assert_select "td", text: /tax number changed/
  end

  test "Assurance lists a paid invoice that was edited afterwards, and not one edited before any payment" do
    get assurance_path(tab: "documents")
    assert_select "table tbody tr", 1
    assert_select "td a[href=?]", invoice_path(@invoice)
    assert_select "td a[href=?]", invoice_path(@clean), count: 0

    Current.organization = @org
    @clean.void!
    Current.reset
    get assurance_path(tab: "documents")
    assert_select "table tbody tr", 1, "voiding an unpaid invoice is ordinary"
  end

  test "History and Assurance sit under Reports in the navigation" do
    [ history_path, assurance_path ].each do |path|
      get path
      assert_select "nav.app-nav a[aria-current=page]", text: "Reports", count: 1
    end
  end

  test "Reports links to History and Assurance" do
    get reports_path
    assert_select "main a[href=?]", history_path
    assert_select "main a[href=?]", assurance_path
  end
end
