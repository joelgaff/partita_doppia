require "test_helper"

# Stage 10: recurring invoices, budgets, sending, and find and recode.
class Api::V1::WriteRestTest < ApiTestCase
  include ActionMailer::TestHelper

  setup do
    travel_to Date.new(2026, 6, 15)
    @bank  = create_bank_account(@org, name: "Checking", code: "090")
    @ar    = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @rent  = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @other = Plutus::Expense.create!(tenant: @org, name: "Premises", code: "410")
    @org.settings.update!(receivable_account: @ar, bank_account: @bank)
    @acme  = @org.contacts.create!(name: "Acme", kind: "customer", email: "billing@acme.example")
    @invoice = create_invoice(@org, contact: @acme, client_name: "Acme", amount: 250, receivable: @ar, revenue: @sales, date: Date.new(2026, 6, 1), state: "approved")
  end

  # ── Recurring invoices ──

  test "a recurring invoice is made, changed, run and removed" do
    api_post "/recurring_invoices", { contact_id: @acme.id, client_name: "Acme", frequency: "monthly", interval: 1, next_run_on: "2026-07-01", net_days: 14,
                                      lines: [ { description: "Retainer", quantity: 1, unit_amount: "500", account_id: @sales.id } ] }
    assert_response :created
    id = json["id"]
    assert_equal [ "Acme", "monthly", "2026-07-01", 14, true, [ "500.00" ] ],
                 [ *json.values_at("client_name", "frequency", "next_run_on", "net_days", "active"), json["lines"].map { |l| l["amount"] } ]

    api_patch "/recurring_invoices/#{id}", { active: false, lines: [ { description: "Bigger retainer", quantity: 1, unit_amount: "650", account_id: @sales.id } ] }
    assert_equal [ false, [ "Bigger retainer" ] ], [ json["active"], json["lines"].map { |l| l["description"] } ]

    assert_difference -> { @org.documents.invoices.count }, 1 do
      api_post "/recurring_invoices/#{id}/run"
    end
    assert_response :created
    assert_equal [ "invoice", "650.00", @acme.id ], json.values_at("type", "total", "contact_id")

    api_delete "/recurring_invoices/#{id}"
    assert_response :no_content
    api_post "/recurring_invoices", { client_name: "Nobody", frequency: "hourly", next_run_on: "2026-07-01", lines: [] }
    assert_refused "invalid"
  end

  # ── Budgets ──

  test "a budget is made with figures, which are then set, changed and cleared" do
    api_post "/budgets", { name: "Overall 2026", lines: [ { account_id: @sales.id, month: "2026-01", amount: "2000" }, { account_id: @rent.id, month: "2026-01-01", amount: "900" } ] }
    assert_response :created
    id = json["id"]
    assert_equal [ "Overall 2026", "2026-01-01", 2 ], [ json["name"], json["first_month"], json["lines"].size ]

    api_patch "/budgets/#{id}", { name: "Overall", lines: [ { account_id: @sales.id, month: "2026-01", amount: "2500" }, { account_id: @sales.id, month: "2026-02", amount: "2600" },
                                                           { account_id: @rent.id, month: "2026-01", amount: nil } ] }
    assert_response :success
    assert_equal "Overall", json["name"]
    assert_equal [ [ @sales.id, "2026-01-01", "2500.00" ], [ @sales.id, "2026-02-01", "2600.00" ] ], json["lines"].map { |l| l.values_at("account_id", "month", "amount") }

    api_patch "/budgets/#{id}", { lines: [ { account_id: @sales.id, month: "soon", amount: "1" } ] }
    assert_refused "invalid", /not a month/
    api_patch "/budgets/#{id}", { lines: [ { account_id: Plutus::Revenue.create!(tenant: stranger_org, name: "Theirs").id, month: "2026-03", amount: "1" } ] }
    assert_refused "invalid", /not in this organi/
    api_get "/budgets/#{id}"
    assert_equal 2, json["lines"].size, "a refused save changes nothing"

    api_delete "/budgets/#{id}"
    assert_response :no_content
  end

  # ── Sending ──

  test "an invoice is emailed with its PDF, marked sent, and the sending is in its history" do
    assert_enqueued_emails 1 do
      api_post "/invoices/#{@invoice.id}/send_email", { to: [ "billing@acme.example", "ap@acme.example" ], subject: "Your invoice", copy_to: "me@example.com" }
    end
    assert_response :success
    assert_not_nil json["sent_at"]
    emailed = json["history"].find { |e| e["action"] == "emailed" }
    assert_equal [ "billing@acme.example, ap@acme.example", "Your invoice", "me@example.com" ], emailed["details"].values_at("to", "subject", "copy_to")
    assert_match(/via API token Writer/, emailed["by"])
  end

  test "an invoice is not emailed to nobody, to a bad address, or while a draft" do
    assert_no_enqueued_emails do
      api_post "/invoices/#{@invoice.id}/send_email", { to: [] }
      assert_refused "invalid_parameter", /to/, status: :bad_request
      api_post "/invoices/#{@invoice.id}/send_email", { to: "not an address" }
      assert_refused "invalid", /email address/
      draft = create_invoice(@org, contact: @acme, client_name: "Acme", amount: 5, receivable: @ar, revenue: @sales, state: "draft")
      api_post "/invoices/#{draft.id}/send_email", { to: "billing@acme.example" }
      assert_refused "invalid", /draft/
    end
  end

  test "an invoice sent some other way is marked sent, and unmarked" do
    api_post "/invoices/#{@invoice.id}/mark_sent"
    assert_not_nil json["sent_at"]
    api_post "/invoices/#{@invoice.id}/mark_unsent"
    assert_nil json["sent_at"]
  end

  test "a statement is emailed to a customer, and that is in the history" do
    assert_enqueued_emails 1 do
      api_post "/statements", { contact_id: @acme.id, email: "billing@acme.example", from: "2026-06-01", to: "2026-06-30" }
    end
    assert_response :created
    assert_equal({ "contact_id" => @acme.id, "email" => "billing@acme.example", "kind" => "activity", "from" => "2026-06-01", "to" => "2026-06-30" }, json)
    assert_equal "statement sent", AuditEvent.where(subject_type: "Contact").last.action

    assert_no_enqueued_emails do
      api_post "/statements", { contact_id: @acme.id, email: "nope" }
      assert_refused "invalid", /email address/
      api_post "/statements", { contact_id: stranger_org.contacts.create!(name: "Them").id, email: "a@b.example" }
      assert_response :not_found
    end
  end

  test "sending is slowed down" do
    stub_method(Rails.cache, :increment, ->(key, *, **) { key.to_s.include?("api-sending") ? 10_000 : 1 }) do
      assert_no_enqueued_emails { api_post "/invoices/#{@invoice.id}/send_email", { to: "billing@acme.example" } }
      assert_refused "rate_limited", status: :too_many_requests
      api_get "/invoices/#{@invoice.id}"
      assert_response :success, "reading is not"
    end
  end

  # ── Find and recode ──

  test "lines on an account are found, then moved to another" do
    first  = create_expense(@org, vendor: "Landlord", amount: 900, category: @rent, bank_account: @bank, date: Date.new(2026, 5, 1))
    second = create_expense(@org, vendor: "Landlord", amount: 950, category: @rent, bank_account: @bank, date: Date.new(2026, 6, 1))

    api_get "/recodings", account_id: @rent.id, from: "2026-05-01", to: "2026-06-30"
    assert_response :success
    assert_equal [ [ "expense", first.id, "2026-05-01", "900.00" ], [ "expense", second.id, "2026-06-01", "950.00" ] ],
                 json["lines"].map { |l| [ l.dig("document", "type"), l.dig("document", "id"), l["date"], l["amount"] ] }
    assert_equal "1850.00", json["total"]
    key = json["lines"].last["key"]

    api_post "/recodings", { account_id: @rent.id, to_account_id: @other.id, line_keys: [ key ] }
    assert_response :created
    assert_equal({ "moved" => 1, "billed" => 0, "skipped" => 0, "locked" => 0 }, json)
    assert_equal [ 900, 950 ], [ @rent.reload.balance, @other.reload.balance ]
  end

  test "recoding needs lines named and something to do; a locked document is passed over" do
    expense = create_expense(@org, vendor: "Landlord", amount: 900, category: @rent, bank_account: @bank, date: Date.new(2026, 5, 1))
    api_post "/recodings", { account_id: @rent.id, to_account_id: @other.id }
    assert_refused "invalid_parameter", /line_keys/, status: :bad_request
    api_post "/recodings", { account_id: @rent.id, line_keys: [ "line_item_#{expense.line_items.first.id}" ] }
    assert_refused "invalid"

    @org.settings.update!(lock_date: Date.new(2026, 5, 31))
    api_post "/recodings", { account_id: @rent.id, to_account_id: @other.id, line_keys: [ "line_item_#{expense.line_items.first.id}" ] }
    assert_equal [ 0, 1 ], json.values_at("moved", "locked")
    assert_equal 900, @rent.reload.balance
  end

  test "a read token can read what would be recoded and nothing more" do
    api_get "/recodings", account_id: @rent.id
    assert_response :success
    api_post "/recodings", { account_id: @rent.id, to_account_id: @other.id, line_keys: [ "x" ] }, token: @api_token
    assert_response :forbidden
    api_post "/invoices/#{@invoice.id}/send_email", { to: "billing@acme.example" }, token: @api_token
    assert_response :forbidden
  end
end
