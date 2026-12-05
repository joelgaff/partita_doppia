require "test_helper"

# Stage 9: bringing a statement in and reconciling its lines.
class Api::V1::WriteBankingTest < ApiTestCase
  setup do
    travel_to Date.new(2026, 6, 15)
    @bank    = create_bank_account(@org, name: "Checking", code: "090")
    @savings = create_bank_account(@org, name: "Savings", code: "091", kind: "savings")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @rent    = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @org.settings.update!(receivable_account: @ar, bank_account: @bank)
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer")
    @invoice = create_invoice(@org, contact: @acme, client_name: "Acme", amount: 250, receivable: @ar, revenue: @sales, date: Date.new(2026, 6, 1), state: "approved")
    @credit  = line(250, payee: "ACME", description: "ACH CREDIT ACME")
    @debit   = line(-900, payee: "LANDLORD LLC", description: "ACH DEBIT RENT")
  end

  def line(amount, bank: @bank, **attrs) = @org.bank_transactions.create!(bank_account: bank, posted_on: Date.new(2026, 6, 10), amount: amount, **attrs)
  def balance(account) = account.reload.balance

  # ── Bringing a statement in ──

  test "statement lines sent as records are added once" do
    body = { bank_account_id: @bank.id, lines: [ { date: "2026-06-11", amount: "-40.00", payee: "Cloudflare", description: "CARD 1234", external_id: "FIT-9" },
                                                 { date: "2026-06-12", amount: "15.5", payee: "Interest" } ] }
    assert_difference -> { BankTransaction.count }, 2 do
      api_post "/bank_statements", body
    end
    assert_response :created
    assert_equal({ "bank_account_id" => @bank.id, "imported" => 2, "duplicates" => 0, "errors" => [], "rules_applied" => 0, "rules_suggested" => 0, "statement_balance" => nil }, json)

    assert_no_difference -> { BankTransaction.count } do
      api_post "/bank_statements", body
    end
    assert_equal [ 0, 2 ], json.values_at("imported", "duplicates")
  end

  test "a CSV file's text is read as the page reads it" do
    csv = "Date,Amount,Payee,Description\n2026-06-11,-40.00,Cloudflare,CARD 1234\n2026-06-12,oops,Bad,row\n"
    api_post "/bank_statements", { bank_account_id: @bank.id, content: csv, filename: "june.csv" }

    assert_response :created
    assert_equal 1, json["imported"]
    assert_match(/row 3/, json["errors"].sole)
  end

  test "an OFX file names its own account and carries the statement balance" do
    @bank.update!(last_four: "4821")
    api_post "/bank_statements", { content: file_fixture("ofx/checking_sgml.qfx").read, filename: "checking.qfx" }

    assert_response :created
    assert_equal [ @bank.id, 3, "4321.55" ], json.values_at("bank_account_id", "imported", "statement_balance")
    assert_equal BigDecimal("4321.55"), @bank.reload.statement_balance
  end

  test "a statement needs an account and something to read" do
    api_post "/bank_statements", { content: "Date,Amount\n2026-06-11,5\n" }
    assert_refused "invalid_parameter", /bank_account_id/, status: :bad_request
    api_post "/bank_statements", { bank_account_id: @bank.id }
    assert_refused "invalid_parameter", /lines or content/, status: :bad_request
    api_post "/bank_statements", { bank_account_id: @bank.id, content: "Nothing,Useful\n1,2\n" }
    assert_refused "invalid", /Missing required columns/
    api_post "/bank_statements", { bank_account_id: create_bank_account(stranger_org, name: "Theirs").id, lines: [ { date: "2026-06-11", amount: "1" } ] }
    assert_response :not_found
    api_post "/bank_statements", { bank_account_id: @bank.id, content: "x" * 6.megabytes }
    assert_refused "invalid_parameter", /too large/i, status: :bad_request
  end

  test "rules run on what a statement brings in, and answer to the history" do
    @org.bank_rules.create!(name: "Rent", amount_sign: "out", action_kind: "Expense", account: @rent, contact: @org.contacts.create!(name: "Landlord", kind: "vendor"),
                            auto_apply: true, conditions_attributes: [ { field: "payee", operator: "contains", value: "landlord" } ])
    api_post "/bank_statements", { bank_account_id: @bank.id, lines: [ { date: "2026-06-13", amount: "-900", payee: "LANDLORD LLC" } ] }
    assert_equal [ 1, 1 ], json.values_at("imported", "rules_applied")
    assert_equal 900, balance(@rent)
  end

  # ── Reconciling a line ──

  test "match settles an invoice with the line" do
    api_post "/bank_transactions/#{@credit.id}/match", { document_id: @invoice.id }

    assert_response :success
    assert_equal [ "matched", 1 ], [ json["status"], json["payment_ids"].size ]
    assert_equal 0, @invoice.reload.balance_due
    assert_equal @credit, @invoice.payments.sole.bank_transaction
  end

  test "match can take part of the line; what a line can't do is refused" do
    api_post "/bank_transactions/#{@credit.id}/match", { document_id: @invoice.id, amount: "100" }
    assert_equal "unmatched", json["status"], "150 is still to place"
    assert_equal 150, @invoice.reload.balance_due

    api_post "/bank_transactions/#{@credit.id}/match", { document_id: @invoice.id, amount: "500" }
    assert_refused "invalid", /more than/
    api_post "/bank_transactions/#{@credit.id}/match", {}
    assert_refused "invalid_parameter", status: :bad_request
    api_post "/bank_transactions/#{@credit.id}/match", { document_id: 0 }
    assert_response :not_found
  end

  test "categorize makes the expense or deposit a line is, and links it" do
    api_post "/bank_transactions/#{@debit.id}/categorize", { account_id: @rent.id, contact_name: "Landlord", memo: "June rent" }

    assert_response :success
    assert_equal "matched", json["status"]
    expense = @org.documents.find(json.dig("document", "id"))
    assert_equal [ "expense", BigDecimal("900"), "Landlord", "reconcile" ], [ json.dig("document", "type"), expense.total, expense.counterparty, expense.source ]
    assert_equal 900, balance(@rent)

    api_post "/bank_transactions/#{@debit.id}/categorize", { account_id: @rent.id, contact_name: "Landlord" }
    assert_refused "invalid", /already matched/
    api_post "/bank_transactions/#{@credit.id}/categorize", { account_id: @sales.id }
    assert_refused "invalid", /Name who/
    api_post "/bank_transactions/#{@credit.id}/categorize", { account_id: Plutus::Revenue.create!(tenant: stranger_org, name: "Theirs").id, contact_name: "X" }
    assert_response :not_found
  end

  test "transfer makes the other side in another of your accounts" do
    out = line(-300, payee: "TRANSFER TO SAVINGS")
    api_post "/bank_transactions/#{out.id}/transfer", { other_bank_account_id: @savings.id }

    assert_response :success
    assert_equal [ "matched", "transfer" ], [ json["status"], json.dig("document", "type") ]
    assert_equal [ -300, 300 ], [ balance(@bank.account), balance(@savings.account) ]

    api_post "/bank_transactions/#{@debit.id}/transfer", { other_bank_account_id: @bank.id }
    assert_refused "invalid", /different account/
  end

  test "allocate splits a line across documents and sweeps up the rest" do
    second  = create_invoice(@org, contact: @acme, client_name: "Acme", amount: 100, receivable: @ar, revenue: @sales, date: Date.new(2026, 6, 2), state: "approved")
    deposit = line(400, payee: "ACME", description: "ACH CREDIT")

    api_post "/bank_transactions/#{deposit.id}/allocate", { allocations: [ { document_id: @invoice.id, amount: "250" }, { document_id: second.id, amount: "100" } ],
                                                            remainder: { account_id: @sales.id, contact_name: "Acme" } }
    assert_response :success
    assert_equal [ "matched", 2 ], [ json["status"], json["payment_ids"].size ]
    assert_equal [ 0, 0 ], [ @invoice.reload.balance_due, second.reload.balance_due ]
    assert_equal BigDecimal("50"), @org.documents.find(json.dig("document", "id")).total
  end

  test "ignore sets a line aside; unmatch undoes whatever was done" do
    api_post "/bank_transactions/#{@debit.id}/ignore"
    assert_equal "ignored", json["status"]
    api_post "/bank_transactions/#{@debit.id}/unmatch"
    assert_equal "unmatched", json["status"]

    api_post "/bank_transactions/#{@credit.id}/match", { document_id: @invoice.id }
    api_post "/bank_transactions/#{@credit.id}/unmatch"
    assert_response :success
    assert_equal [ "unmatched", [] ], json.values_at("status", "payment_ids")
    assert_equal 250, @invoice.reload.balance_due
  end

  test "the lock date holds: a line in a locked period can't make or undo anything" do
    @org.settings.update!(lock_date: Date.new(2026, 6, 12))
    api_post "/bank_transactions/#{@debit.id}/categorize", { account_id: @rent.id, contact_name: "Landlord" }
    assert_refused "invalid", /locked/
    api_post "/bank_transactions/#{@credit.id}/match", { document_id: @invoice.id }
    assert_refused "invalid", /locked/
    assert_equal 250, @invoice.reload.balance_due
  end

  test "another organization's line is not there" do
    theirs = stranger_org.bank_transactions.create!(bank_account: create_bank_account(stranger_org, name: "Theirs"), posted_on: Date.current, amount: 5)
    %w[match categorize transfer allocate ignore unmatch].each do |action|
      api_post "/bank_transactions/#{theirs.id}/#{action}", { document_id: @invoice.id }
      assert_response :not_found, action
    end
  end

  test "a read token can do none of it" do
    api_post "/bank_transactions/#{@debit.id}/ignore", nil, token: @api_token
    assert_response :forbidden
    api_post "/bank_statements", { bank_account_id: @bank.id, lines: [ { date: "2026-06-11", amount: "1" } ] }, token: @api_token
    assert_response :forbidden
  end

  # ── Rules ──

  test "bank rules are made, changed, run and removed" do
    landlord = @org.contacts.create!(name: "Landlord", kind: "vendor")
    api_post "/bank_rules", { name: "Rent", amount_sign: "out", action_kind: "Expense", account_id: @rent.id, contact_id: landlord.id, auto_apply: true,
                              conditions: [ { field: "payee", operator: "contains", value: "landlord" } ] }
    assert_response :created
    rule = @org.bank_rules.find(json["id"])
    assert_equal [ "Rent", true, @rent.id, [ %w[payee contains landlord] ] ], [ json["name"], json["auto_apply"], json["account_id"], json["conditions"].map { |c| c.values_at("field", "operator", "value") } ]

    api_post "/bank_rules/apply"
    assert_response :success
    assert_equal({ "applied" => 1, "suggested" => 0 }, json)
    assert_equal "matched", @debit.reload.status

    api_patch "/bank_rules/#{rule.id}", { active: false, conditions: [ { field: "payee", operator: "contains", value: "llc" } ] }
    assert_equal [ false, [ "llc" ] ], [ json["active"], json["conditions"].map { |c| c["value"] } ]
    api_delete "/bank_rules/#{rule.id}"
    assert_response :no_content

    northwind = @org.contacts.create!(name: "Northwind", kind: "customer")
    api_post "/bank_rules", { name: "Flights", amount_sign: "out", action_kind: "Expense", account_id: @rent.id, contact_id: landlord.id, billable_to_id: northwind.id,
                              conditions: [ { field: "payee", operator: "contains", value: "delta" } ] }
    assert_response :created
    assert_equal northwind.id, json["billable_to_id"]
    api_patch "/bank_rules/#{json['id']}", { billable_to_id: nil }
    assert_nil json["billable_to_id"]
    api_patch "/bank_rules/#{json['id']}", { billable_to_id: stranger_org.contacts.create!(name: "Theirs", kind: "customer").id }
    assert_refused "invalid"

    api_post "/bank_rules", { name: "Nothing", action_kind: "Expense" }
    assert_refused "invalid"
    api_post "/bank_rules", { name: "Theirs", amount_sign: "out", action_kind: "Expense", account_id: Plutus::Expense.create!(tenant: stranger_org, name: "X").id,
                              conditions: [ { field: "payee", operator: "contains", value: "x" } ] }
    assert_includes [ 404, 422 ], response.status
  end
end
