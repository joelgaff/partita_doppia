require "test_helper"

# The organization's history and how its books are set up.
class Api::V1::HistoryTest < ApiTestCase
  setup do
    Current.user = users(:one)
    travel_to(Time.utc(2026, 3, 1, 9)) { @acme = @org.contacts.create!(name: "Acme", kind: "customer", email: "old@acme.example") }
    travel_to(Time.utc(2026, 3, 5, 9)) { @acme.update!(email: "new@acme.example", tax_number: "TX-1") }
    Current.user = nil
    travel_to(Time.utc(2026, 3, 9, 9)) { @birch = @org.contacts.create!(name: "Birch", kind: "vendor") }
    @events = AuditEvent.where(subject_type: "Contact").order(:id).to_a
  end

  def ids = json.map { |e| e["id"] }
  def contact_events = json.select { |e| e["subject_type"] == "Contact" }

  test "history: newest first, who did what to which record" do
    api_get "/history", kind: "Contact"

    assert_equal @events.reverse.map(&:id), ids
    edit = json.second
    assert_equal({ "id" => @events.second.id, "at" => "2026-03-05T09:00:00.000Z", "actor" => "User One (one@example.com)", "user_id" => users(:one).id,
                   "kind" => "Contacts", "subject_type" => "Contact", "subject_id" => @acme.id, "subject_label" => "Acme", "action" => "updated",
                   "changes" => { "email" => [ "old@acme.example", "new@acme.example" ], "tax_number" => "changed" },
                   "summary" => "email: old@acme.example → new@acme.example; tax number changed", "settled" => false }, edit)
    assert_equal [ "Automatic", nil ], json.first.values_at("actor", "user_id")
  end

  test "a secret field's values are never in the history" do
    api_get "/history"
    assert_no_match(/TX-1/, response.body)
  end

  test "history narrows by person, kind, record and dates" do
    api_get "/history", user_id: users(:one).id, kind: "Contact"
    assert_equal @events.first(2).reverse.map(&:id), ids
    api_get "/history", subject_type: "Contact", subject_id: @birch.id
    assert_equal [ @events.last.id ], ids
    api_get "/history", kind: "Contact", from: "2026-03-05", to: "2026-03-05"
    assert_equal [ @events.second.id ], ids
    api_get "/history", kind: "Nonsense"
    assert_response :bad_request
  end

  test "history is paged" do
    api_get "/history", per_page: 1, kind: "Contact"
    assert_equal 1, json.size
    assert_equal "3", response.headers["X-Total-Count"]
  end

  test "reading through the API leaves no history of its own" do
    assert_no_difference -> { AuditEvent.count } do
      api_get "/history"
      api_get "/contacts"
    end
  end

  test "organization: how the books are set up" do
    bank = create_bank_account(@org, name: "Checking")
    ar   = Plutus::Asset.create!(tenant: @org, name: "AR")
    @org.settings.update!(receivable_account: ar, bank_account: bank, lock_date: Date.new(2026, 2, 28), invoice_prefix: "INV-")

    api_get "/organization"
    assert_equal [ ar.id, nil, bank.id, nil, "2026-02-28", 12, "INV-", @org.settings.next_invoice_number ],
                 json.values_at("receivable_account_id", "payable_account_id", "bank_account_id", "billable_income_account_id", "lock_date",
                                "financial_year_end_month", "invoice_prefix", "next_invoice_number")
  end
end
