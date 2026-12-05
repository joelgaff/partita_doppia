require "test_helper"

# Statement lines, where reconciliation stands, bank rules and recurring invoices.
class Api::V1::BankingTest < ApiTestCase
  setup do
    @bank  = create_bank_account(@org, name: "Checking", code: "090")
    @card  = create_bank_account(@org, name: "Card", code: "091", kind: "credit_card")
    @ar    = Plutus::Asset.create!(tenant: @org, name: "AR")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @rent  = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @org.settings.update!(receivable_account: @ar, bank_account: @bank)
    @landlord = @org.contacts.create!(name: "Landlord", kind: "vendor")
    @expense  = create_expense(@org, contact: @landlord, vendor: "Landlord", amount: 900, category: @rent, bank_account: @bank, date: Date.new(2026, 3, 1))
    @matched  = line(@bank, Date.new(2026, 3, 1), -900, payee: "LANDLORD LLC", description: "ACH DEBIT", external_id: "FIT-1", status: "matched", document: @expense)
    @waiting  = line(@bank, Date.new(2026, 3, 9), 250.5, payee: "Acme", description: "ACH CREDIT ACME", reference: "REF 7")
    @ignored  = line(@bank, Date.new(2026, 3, 10), -1, description: "Bank test", status: "ignored")
    @on_card  = line(@card, Date.new(2026, 3, 11), -40, payee: "Cloudflare")
    @bank.update!(statement_balance: -650.5, statement_balance_at: Time.utc(2026, 3, 12))
  end

  def line(bank, date, amount, **attrs) = @org.bank_transactions.create!(bank_account: bank, posted_on: date, amount: amount, **attrs)
  def ids = json.map { |r| r["id"] }

  test "statement lines: newest first, each saying what it was matched to" do
    api_get "/bank_transactions"

    assert_equal [ @on_card, @ignored, @waiting, @matched ].map(&:id), ids
    assert_equal({ "id" => @matched.id, "bank_account_id" => @bank.id, "posted_on" => "2026-03-01", "payee" => "LANDLORD LLC", "description" => "ACH DEBIT",
                   "reference" => nil, "amount" => "-900.00", "status" => "matched", "document" => { "type" => "expense", "id" => @expense.id },
                   "payment_ids" => [], "suggestion" => nil, "bank_rule_id" => nil, "external_id" => "FIT-1" },
                 json.last.except("created_at", "updated_at"))
    assert_nil json.first["document"]
  end

  test "a line settled by a payment names it" do
    invoice = create_invoice(@org, client_name: "Acme", amount: 250.5, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 2), state: "approved")
    payment = invoice.payments.create!(organization: @org, amount: 250.5, paid_on: Date.new(2026, 3, 9), bank_account: @bank, bank_transaction: @waiting)
    api_get "/bank_transactions/#{@waiting.id}"
    assert_equal [ payment.id ], json["payment_ids"]
  end

  test "statement lines narrow by account, status, dates and words" do
    api_get "/bank_transactions", bank_account_id: @card.id
    assert_equal [ @on_card.id ], ids
    api_get "/bank_transactions", status: "unmatched"
    assert_equal [ @on_card.id, @waiting.id ], ids
    api_get "/bank_transactions", from: "2026-03-09", to: "2026-03-10"
    assert_equal [ @ignored.id, @waiting.id ], ids
    api_get "/bank_transactions", q: "acme"
    assert_equal [ @waiting.id ], ids
    api_get "/bank_transactions", status: "lost"
    assert_response :bad_request
  end

  test "reconciliation: each bank account's books beside its statement" do
    api_get "/reconciliation"

    assert_response :success
    checking, card = json
    assert_equal({ "bank_account_id" => @bank.id, "name" => "Checking", "ledger_balance" => "-900.00", "statement_balance" => "-650.50",
                   "statement_balance_at" => "2026-03-12T00:00:00.000Z", "difference" => "249.50", "unmatched_count" => 1, "unmatched_total" => "250.50" }, checking)
    assert_equal [ "Card", "0.00", nil, nil, 1, "-40.00" ], card.values_at("name", "ledger_balance", "statement_balance", "difference", "unmatched_count", "unmatched_total")
  end

  test "bank rules with their conditions" do
    rule = @org.bank_rules.create!(name: "Hosting", amount_sign: "out", action_kind: "Expense", account: @rent, contact: @landlord, bank_account: @card, auto_apply: true,
                                   conditions_attributes: [ { field: "payee", operator: "contains", value: "cloudflare" }, { field: "amount", operator: "between", value: "10", value_to: "50" } ])
    api_get "/bank_rules"

    assert_equal [ { "id" => rule.id, "name" => "Hosting", "active" => true, "auto_apply" => true, "match_all" => true, "amount_sign" => "out",
                     "bank_account_id" => @card.id, "action_kind" => "Expense", "contact_id" => @landlord.id, "account_id" => @rent.id, "tax_rate_id" => nil,
                     "transfer_bank_account_id" => nil, "billable_to_id" => nil, "tracking_option_ids" => [],
                     "conditions" => [ { "field" => "payee", "operator" => "contains", "value" => "cloudflare", "value_to" => nil },
                                       { "field" => "amount", "operator" => "between", "value" => "10", "value_to" => "50" } ] } ],
                 json.map { |r| r.except("position", "created_at", "updated_at") }
    api_get "/bank_rules/#{rule.id}"
    assert_equal "Hosting", json["name"]
  end

  test "recurring invoices with their lines" do
    acme = @org.contacts.create!(name: "Acme", kind: "customer")
    recurring = @org.recurring_invoices.create!(client_name: "Acme", contact: acme, receivable_account: @ar, frequency: "monthly", interval: 1, next_run_on: Date.new(2026, 4, 1),
                                                line_items_attributes: [ { description: "Retainer", quantity: 1, unit_amount: 500, account_id: @sales.id } ])
    api_get "/recurring_invoices"

    assert_equal [ [ recurring.id, "Acme", acme.id, "monthly", 1, "2026-04-01", nil, true, 30 ] ],
                 json.map { |r| r.values_at("id", "client_name", "contact_id", "frequency", "interval", "next_run_on", "end_on", "active", "net_days") }
    assert_equal [ [ "Retainer", "500.00", @sales.id ] ], json.first["lines"].map { |l| l.values_at("description", "amount", "account_id") }
    api_get "/recurring_invoices/#{recurring.id}"
    assert_equal "Acme", json["client_name"]
  end

  test "none of it from another organization" do
    their_bank = create_bank_account(stranger_org, name: "Theirs")
    theirs = stranger_org.bank_transactions.create!(bank_account: their_bank, posted_on: Date.new(2026, 3, 1), amount: 5)
    api_get "/bank_transactions/#{theirs.id}"
    assert_response :not_found
    api_get "/reconciliation"
    assert_not_includes json.map { |r| r["name"] }, "Theirs"
  end
end
