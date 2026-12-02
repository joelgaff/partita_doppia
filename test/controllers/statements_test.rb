require "test_helper"

class StatementsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @bank = create_bank_account(@org, name: "Bank")
    ar    = Plutus::Asset.create!(tenant: @org, name: "AR")
    sales = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @acme = @org.contacts.create!(name: "Acme", kind: "customer", email: "ap@acme.example")
    @invoice = create_invoice(@org, contact: @acme, amount: 1000, receivable: ar, revenue: sales, date: Date.new(2026, 3, 5), due_date: Date.new(2026, 4, 4))
    @invoice.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 3, 20), bank_account: @bank)
    Current.reset
  end

  def march = { contact_id: @acme.id, from: "2026-03-01", to: "2026-03-31" }

  test "a statement is a paper page for one customer, with the activity or just what is outstanding" do
    get reports_statement_path(march)
    assert_response :success
    assert_select ".statement-paper h2", text: /Statement/
    assert_select ".statement-paper", text: /Acme/
    assert_select ".statement-paper td", text: "Opening balance"
    assert_select ".statement-paper td", text: @invoice.label
    assert_select ".statement-paper tr.grand-total td", text: "$600.00"
    assert_select "a[href=?]", reports_statement_path(march.merge(format: :pdf))
    assert_select "form[action=?] input[name=email][value='ap@acme.example']", deliver_reports_statement_path

    get reports_statement_path(march.merge(kind: "outstanding"))
    assert_select ".statement-paper td", text: "Opening balance", count: 0
    assert_select ".statement-paper tr.grand-total td", text: "$600.00"
  end

  test "it answers as a PDF" do
    get reports_statement_path(march.merge(format: :pdf))
    assert_equal "application/pdf", response.media_type
    assert response.body.start_with?("%PDF-")
    assert_match(/statement-acme-2026-03-31\.pdf/, response.headers["Content-Disposition"])
  end

  test "emailing it sends the PDF to the address given, and says so" do
    assert_enqueued_emails 1 do
      post deliver_reports_statement_path, params: march.merge(email: "books@acme.example")
    end
    assert_redirected_to reports_statement_path(march)
    follow_redirect!
    assert_select ".flash", text: /Statement sent to books@acme\.example/
    sent = AuditEvent.where(subject_type: "Contact", action: "statement sent").last
    assert_equal [ @acme.id, "Acme" ], [ sent.subject_id, sent.subject_label ]
    assert_equal({ "to" => "books@acme.example", "period" => "Mar 2026" }, sent.changed_fields)
    assert_equal "to books@acme.example; period Mar 2026", sent.summary

    assert_no_enqueued_emails do
      post deliver_reports_statement_path, params: march.merge(email: "not an address")
    end
    assert_redirected_to reports_statement_path(march)
  end

  test "another organisation's contact, or none, is not found" do
    theirs = Organization.create!(name: "Elsewhere").contacts.create!(name: "Theirs", kind: "customer")
    get reports_statement_path(contact_id: theirs.id)
    assert_response :not_found
    get reports_statement_path
    assert_response :not_found
  end
end
