require "test_helper"

# What the app would do with a statement line, and taking it up on it.
class Api::V1::SuggestionsTest < ApiTestCase
  setup do
    travel_to Date.new(2026, 6, 15)
    @bank    = create_bank_account(@org, name: "Checking", code: "090")
    @savings = create_bank_account(@org, name: "Savings", code: "091", kind: "savings")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting", code: "410")
    @rent    = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @org.settings.update!(receivable_account: @ar, bank_account: @bank)
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer")
    @invoice = create_invoice(@org, contact: @acme, client_name: "Acme", amount: 250, receivable: @ar, revenue: @sales, date: Date.new(2026, 6, 8), state: "approved")
  end

  def line(amount, bank: @bank, on: Date.new(2026, 6, 10), **attrs) = @org.bank_transactions.create!(bank_account: bank, posted_on: on, amount: amount, **attrs)

  # A line a person coded on the reconcile page.
  def coded(description, on:, account: @hosting, contact: "Blue Pixel Hosting", amount: -48, payee: nil, **coding)
    Reconciliation::Categorize.new(line(amount, description: description, on: on, **{ payee: payee }.compact), account: account, contact_name: contact, **coding).call
  end

  def remembered(**coding) = 3.times { |i| coded("BLUEPIXEL HOSTING 0#{i + 3}/02", on: Date.new(2026, 3 + i, 2), **coding) }
  def kinds = json.map { |s| s["kind"] }

  # ── Reading them ──

  test "an invoice for the amount is suggested, confidently, with what it is coded to" do
    credit = line(250, payee: "ACME", description: "ACH CREDIT ACME")
    api_get "/bank_transactions/#{credit.id}/suggestions"

    assert_response :success
    suggestion = json.sole
    assert_equal [ "document", true, { "type" => "invoice", "id" => @invoice.id } ], suggestion.values_at("kind", "confident", "target")
    assert_operator suggestion["score"], :>=, 100
    assert_match(/250\.00/, suggestion["label"])
    assert_equal [ "200 Sales" ], suggestion.dig("coding", "accounts")
  end

  test "an invoice near the amount is listed but not confident" do
    credit = line(245, payee: "ACME")
    api_get "/bank_transactions/#{credit.id}/suggestions"
    assert_equal [ [ "document", false ] ], json.map { |s| s.values_at("kind", "confident") }
  end

  test "a rule comes first and says what it would make" do
    klass  = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ])
    north  = klass.options.sole
    owner  = @org.contacts.create!(name: "Landlord LLC", kind: "vendor")
    rule   = @org.bank_rules.create!(name: "Rent", action_kind: "Expense", account: @rent, contact: owner, tracking_option_ids: [ north.id ],
                                     conditions_attributes: [ { field: "description", operator: "contains", value: "rent" } ])
    debit  = line(-900, payee: "LANDLORD LLC", description: "ACH DEBIT RENT")
    api_get "/bank_transactions/#{debit.id}/suggestions"

    first = json.first
    assert_equal [ "rule", true, { "type" => "bank_rule", "id" => rule.id } ], first.values_at("kind", "confident", "target")
    assert_equal({ "account_id" => @rent.id, "tax_rate_id" => nil, "contact_name" => "Landlord LLC", "tracking_option_ids" => [ north.id ],
                   "memo" => nil, "billable_to" => nil, "accounts" => [ "400 Rent" ], "tracking" => [ "North" ] }, first["coding"])
  end

  test "a rule that bills a customer says so in its coding, and accepting it flags the expense" do
    northwind = @org.contacts.create!(name: "Northwind", kind: "customer")
    rule  = @org.bank_rules.create!(name: "Rent", action_kind: "Expense", account: @rent, contact: @org.contacts.create!(name: "Landlord LLC", kind: "vendor"), billable_to: northwind,
                                    conditions_attributes: [ { field: "description", operator: "contains", value: "rent" } ])
    debit = line(-900, payee: "LANDLORD LLC", description: "ACH DEBIT RENT")
    api_get "/bank_transactions/#{debit.id}/suggestions"
    assert_equal "Northwind", json.first["coding"]["billable_to"]

    api_post "/bank_transactions/#{debit.id}/accept_suggestion", { kind: "rule", target_id: rule.id }
    assert_response :success
    assert_equal northwind, debit.reload.document.billable_to
  end

  test "what the books remember about a payee: the coding, how often, and whether it is sure" do
    @org.contacts.create!(name: "Northwind", kind: "customer")
    remembered(memo: "Monthly hosting", billable_to: "Northwind")
    fresh = line(-48, description: "BLUEPIXEL HOSTING 06/02")
    api_get "/bank_transactions/#{fresh.id}/suggestions"

    memory = json.sole
    assert_equal [ "memory", true, nil, 3 ], memory.values_at("kind", "confident", "target", "count")
    assert_equal [ @hosting.id, "Blue Pixel Hosting", "Monthly hosting", "Northwind" ], memory["coding"].values_at("account_id", "contact_name", "memo", "billable_to")
  end

  test "a payee coded once is a hint, not a sure thing" do
    coded("BLUEPIXEL HOSTING 05/02", on: Date.new(2026, 5, 2))
    fresh = line(-48, description: "BLUEPIXEL HOSTING 06/02")
    api_get "/bank_transactions/#{fresh.id}/suggestions"
    assert_equal [ [ "memory", false, 1 ] ], json.map { |s| s.values_at("kind", "confident", "count") }
  end

  test "the mirror line in another account is a transfer, never a sure one" do
    out   = line(-500, description: "TRANSFER TO SAVINGS")
    other = line(500, bank: @savings, description: "TRANSFER FROM CHECKING")
    api_get "/bank_transactions/#{out.id}/suggestions"

    pair = json.sole
    assert_equal [ "transfer_pair", false, { "type" => "bank_transaction", "id" => other.id } ], pair.values_at("kind", "confident", "target")
    assert_equal @savings.id, pair["other_bank_account_id"]
  end

  test "a line with nothing to go on, or already dealt with, has no suggestions" do
    api_get "/bank_transactions/#{line(-7, description: "MYSTERY").id}/suggestions"
    assert_equal [], json

    credit = line(250, payee: "ACME")
    Reconciliation::MatchDocument.new(credit, @invoice).call
    api_get "/bank_transactions/#{credit.id}/suggestions"
    assert_equal [], json
  end

  test "the list of lines carries each waiting line's best suggestion" do
    credit  = line(250, payee: "ACME", on: Date.new(2026, 6, 11))
    mystery = line(-7, description: "MYSTERY", on: Date.new(2026, 6, 10))
    api_get "/bank_transactions"

    assert_equal [ credit.id, mystery.id ], json.map { |l| l["id"] }
    assert_equal [ "document", true ], json.first["suggestion"].values_at("kind", "confident")
    assert_nil json.second["suggestion"]

    api_get "/bank_transactions/#{credit.id}"
    assert_equal "document", json.dig("suggestion", "kind")
  end

  test "another organization's line has no suggestions to read" do
    theirs = stranger_org.bank_transactions.create!(bank_account: create_bank_account(stranger_org, name: "Theirs"), posted_on: Date.current, amount: 5)
    api_get "/bank_transactions/#{theirs.id}/suggestions"
    assert_response :not_found
  end

  # ── Taking one up ──

  test "accepting the invoice settles it with the line" do
    credit = line(250, payee: "ACME")
    api_post "/bank_transactions/#{credit.id}/accept_suggestion", { kind: "document", target_id: @invoice.id }

    assert_response :success
    assert_equal [ "matched", nil ], json.values_at("status", "suggestion")
    assert_equal 0, @invoice.reload.balance_due
  end

  test "accepting a rule makes what the rule says" do
    owner = @org.contacts.create!(name: "Landlord LLC", kind: "vendor")
    rule  = @org.bank_rules.create!(name: "Rent", action_kind: "Expense", account: @rent, contact: owner,
                                    conditions_attributes: [ { field: "description", operator: "contains", value: "rent" } ])
    debit = line(-900, description: "ACH DEBIT RENT")
    api_post "/bank_transactions/#{debit.id}/accept_suggestion", { kind: "rule", target_id: rule.id }

    assert_response :success
    assert_equal({ "type" => "expense", "id" => debit.reload.document.id }, json["document"])
    assert_equal @rent, debit.document.line_items.sole.account
  end

  test "accepting what the books remember codes the line as before, and can say who to bill" do
    remembered
    one, two = line(-48, description: "BLUEPIXEL HOSTING 06/02"), line(-48, description: "BLUEPIXEL HOSTING 06/09", on: Date.new(2026, 6, 12))
    api_post "/bank_transactions/#{one.id}/accept_suggestion", { kind: "memory" }

    assert_response :success
    document = one.reload.document
    assert_equal [ @hosting, "Blue Pixel Hosting" ], [ document.line_items.sole.account, document.counterparty ]
    created = document.events.find_by!(action: "created")
    assert_equal [ "memory", "Writer" ], created.details.values_at("via", "api_token")

    api_post "/bank_transactions/#{two.id}/accept_suggestion", { kind: "memory", billable_to: "Northwind" }
    assert_equal "Northwind", two.reload.document.billable_to.name
  end

  test "only a sure suggestion can be accepted; the rest are for match and categorize" do
    near = line(245, payee: "ACME")
    api_post "/bank_transactions/#{near.id}/accept_suggestion", { kind: "document", target_id: @invoice.id }
    assert_refused "invalid", /not a confident suggestion/i
    assert_equal "unmatched", near.reload.status

    coded("BLUEPIXEL HOSTING 05/02", on: Date.new(2026, 5, 2))
    hint = line(-48, description: "BLUEPIXEL HOSTING 06/02")
    api_post "/bank_transactions/#{hint.id}/accept_suggestion", { kind: "memory" }
    assert_refused "invalid", /not a confident suggestion/i
    assert_nil hint.reload.document
  end

  test "a suggestion the line never had is refused, whatever it names" do
    other  = create_invoice(@org, contact: @acme, client_name: "Acme", amount: 999, receivable: @ar, revenue: @sales, date: Date.new(2026, 6, 8), state: "approved")
    credit = line(250, payee: "ACME")
    api_post "/bank_transactions/#{credit.id}/accept_suggestion", { kind: "document", target_id: other.id }
    assert_refused "invalid", /not a confident suggestion/i

    api_post "/bank_transactions/#{credit.id}/accept_suggestion", { kind: "nonsense" }
    assert_refused "invalid_parameter", /kind/, status: :bad_request
    api_post "/bank_transactions/#{credit.id}/accept_suggestion", { kind: "document" }
    assert_refused "invalid_parameter", /target_id/, status: :bad_request
    api_post "/bank_transactions/#{credit.id}/accept_suggestion", { kind: "document", target_id: @invoice.id, account_id: @rent.id }
    assert_refused "invalid_parameter", /account_id/, status: :bad_request
  end

  test "accepting needs a write token" do
    credit = line(250, payee: "ACME")
    api_post "/bank_transactions/#{credit.id}/accept_suggestion", { kind: "document", target_id: @invoice.id }, token: @api_token
    assert_response :forbidden
    assert_equal "unmatched", credit.reload.status
  end

  # ── Only a person teaches the books ──

  test "codings made through the API are not remembered" do
    3.times do |i|
      api_post "/bank_transactions/#{line(-48, description: "BLUEPIXEL HOSTING 0#{i + 3}/02", on: Date.new(2026, 3 + i, 2)).id}/categorize",
               { account_id: @rent.id, contact_name: "Blue Pixel Hosting" }
      assert_response :success
    end
    fresh = line(-48, description: "BLUEPIXEL HOSTING 06/02")
    api_get "/bank_transactions/#{fresh.id}/suggestions"
    assert_equal [], json
  end

  test "an expense entered through the API teaches nothing, and one a token recoded is forgotten" do
    api_post "/expenses", { date: "2026-05-02", contact_name: "Blue Pixel Hosting", bank_account_id: @bank.id,
                            lines: [ { description: "Hosting", quantity: 1, unit_amount: "48.00", account_id: @rent.id } ] }
    assert_response :created
    fresh = line(-48, description: "BLUE PIXEL HOSTING 06/02", on: Date.new(2026, 6, 14))
    api_get "/bank_transactions/#{fresh.id}/suggestions"
    assert_equal [], json.select { |s| s["kind"] == "memory" }

    remembered
    api_get "/bank_transactions/#{fresh.id}/suggestions"
    assert_equal [ true ], json.select { |s| s["kind"] == "memory" }.map { |s| s["confident"] }

    newest = @org.documents.where(documentable_type: "Expense").order(:date).last
    api_patch "/expenses/#{newest.id}", { lines: [ { description: "Hosting", quantity: 1, unit_amount: "48.00", account_id: @rent.id } ] }
    assert_response :success
    assert_equal({ "Accounts" => [ "410 Hosting", "400 Rent" ] }, newest.events.find_by!(action: "edited").details["changes"], "the history says what moved")
    api_get "/bank_transactions/#{fresh.id}/suggestions"
    memory = json.find { |s| s["kind"] == "memory" }
    assert_equal [ false, @hosting.id ], [ memory["confident"], memory.dig("coding", "account_id") ], "two codings by a person are left; the token's is not one"
  end

  test "a token that changes nothing erases nothing" do
    remembered
    @org.documents.where(documentable_type: "Expense").find_each do |expense|
      assert_no_difference -> { expense.events.count } do
        api_patch "/expenses/#{expense.id}", { memo: expense.memo, date: expense.date.iso8601 }
        assert_response :success
      end
    end
    fresh = line(-48, description: "BLUEPIXEL HOSTING 06/02")
    api_get "/bank_transactions/#{fresh.id}/suggestions"
    assert_equal [ true ], json.map { |s| s["confident"] }
  end

  test "an expense a person entered still teaches after a token matched it to its line" do
    3.times do |i|
      on = Date.new(2026, 3 + i, 2)
      expense = @org.documents.create!(date: on, contact_name: "Blue Pixel Hosting", documentable: Expense.new(bank_account: @bank),
                                       line_items_attributes: [ { description: "Hosting", quantity: 1, unit_amount: 48, account: @hosting } ])
      api_post "/bank_transactions/#{line(-48, description: "CARD 99#{i}", on: on).id}/match", { document_id: expense.id }
      assert_response :success
    end
    fresh = line(-48, description: "BLUE PIXEL HOSTING 06/02")
    api_get "/bank_transactions/#{fresh.id}/suggestions"
    assert_equal [ [ "memory", true ] ], json.map { |s| s.values_at("kind", "confident") }, "named for the contact a person gave it"

    card = line(-48, description: "CARD 996")
    api_get "/bank_transactions/#{card.id}/suggestions"
    assert_equal [], json, "but what the token linked it to is not a payee the books know"
  end

  test "a statement sent again can't rename the payee of a line someone has reconciled" do
    3.times { |i| coded("ACH 00#{i}", on: Date.new(2026, 3 + i, 2), contact: "Gusto", amount: -500, payee: "GUSTO") }
    waiting = line(-20, description: "ACH 009", payee: "ONLINE", on: Date.new(2026, 6, 1))
    rows = 3.times.map { |i| { date: Date.new(2026, 3 + i, 2).iso8601, amount: "-500", description: "ACH 00#{i}", payee: "AMZN MKTP", external_id: "x#{i}" } }
    api_post "/bank_statements", { bank_account_id: @bank.id, lines: rows + [ { date: "2026-06-01", amount: "-20", description: "ACH 009", payee: "Bank's Name", external_id: "x9" } ] }

    assert_response :created
    assert_equal 4, json["duplicates"]
    assert_equal [ "GUSTO" ], @org.bank_transactions.where.not(document_id: nil).pluck(:payee).uniq
    assert_equal 3, @org.bank_transactions.where.not(document_id: nil).where.not(external_id: nil).count, "the bank's id is still taken"
    assert_equal "Bank's Name", waiting.reload.payee, "a line still waiting takes the bank's name for it"
  end

  # ── What the review found ──

  test "after part of a line is settled, the answer carries what is suggested now" do
    works  = @org.contacts.create!(name: "Acme Widget Works", kind: "customer")
    part   = create_invoice(@org, contact: works, client_name: "Acme Widget Works", amount: 100, receivable: @ar, revenue: @sales, date: Date.new(2026, 6, 10), state: "approved")
    part.payments.create!(organization: @org, amount: 3, paid_on: Date.new(2026, 6, 10), bank_account: @bank)
    credit = line(100, payee: "ACME WIDGET WORKS")
    api_get "/bank_transactions/#{credit.id}/suggestions"
    assert_equal [ true ], json.select { |s| s["target"] == { "type" => "invoice", "id" => part.id } }.map { |s| s["confident"] }

    api_post "/bank_transactions/#{credit.id}/accept_suggestion", { kind: "document", target_id: part.id }
    assert_response :success
    assert_equal "unmatched", json["status"]
    refute_equal({ "type" => "invoice", "id" => part.id }, json.dig("suggestion", "target"), "it is paid; it is no longer suggested")
  end

  test "a rule since switched off is no longer suggested for the lines it tagged" do
    owner = @org.contacts.create!(name: "Landlord LLC", kind: "vendor")
    rule  = @org.bank_rules.create!(name: "Rent", action_kind: "Expense", account: @rent, contact: owner,
                                    conditions_attributes: [ { field: "description", operator: "contains", value: "rent" } ])
    debit = line(-900, description: "ACH DEBIT RENT", bank_rule: rule)
    rule.update!(active: false)

    api_get "/bank_transactions/#{debit.id}/suggestions"
    assert_equal [], json
    api_post "/bank_transactions/#{debit.id}/accept_suggestion", { kind: "rule", target_id: rule.id }
    assert_refused "invalid", /not a confident suggestion/i
  end

  test "a customer to bill is refused where it would be dropped" do
    credit = line(250, payee: "ACME")
    api_post "/bank_transactions/#{credit.id}/accept_suggestion", { kind: "document", target_id: @invoice.id, billable_to: "Northwind" }
    assert_refused "invalid_parameter", /billable_to/, status: :bad_request
    assert_equal "unmatched", credit.reload.status
  end

  test "a page of waiting lines costs the same however many there are" do
    rule = @org.bank_rules.create!(name: "Rent", action_kind: "Expense", account: @rent, contact: @org.contacts.create!(name: "Landlord LLC", kind: "vendor"),
                                   conditions_attributes: [ { field: "description", operator: "contains", value: "rent" } ])
    remembered
    line(-500, description: "TRANSFER TO SAVINGS")
    line(500, bank: @savings, description: "TRANSFER FROM CHECKING")
    queries = lambda do
      seen    = []
      counter = ->(*, payload) { seen << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { api_get "/bank_transactions", status: "unmatched" }
      seen
    end
    more = ->(i) { line(-900, description: "ACH DEBIT RENT #{i}", bank_rule: rule); line(-48, description: "BLUEPIXEL HOSTING 1#{i}/02"); line(-7 - i, bank: @savings, description: "MYSTERY #{i}") }
    more.call(0)   # one of each kind of suggestion, and one line with none
    few = queries.call
    (1..6).each(&more)
    many = queries.call
    assert_equal 23, response.parsed_body.size
    assert_operator many.size, :<=, few.size, many.tally.select { |_, n| n > 1 }.keys.join("\n")
  end
end
