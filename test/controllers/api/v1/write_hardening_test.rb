require "test_helper"

# What the security review of the write endpoints found, each held by a test.
class Api::V1::WriteHardeningTest < ApiTestCase
  include ActionMailer::TestHelper

  setup do
    travel_to Date.new(2026, 6, 15)
    @bank    = create_bank_account(@org, name: "Checking", code: "090")
    @savings = create_bank_account(@org, name: "Savings", code: "091", kind: "savings")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @rent    = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @org.settings.update!(receivable_account: @ar, payable_account: @ap, bank_account: @bank)
    @acme    = @org.contacts.create!(name: "Acme", kind: "customer", email: "billing@acme.example")
    @invoice = create_invoice(@org, contact: @acme, client_name: "Acme", amount: 250, receivable: @ar, revenue: @sales, date: Date.new(2026, 6, 1), state: "approved")
  end

  def line(amount, **attrs) = @org.bank_transactions.create!(bank_account: @bank, posted_on: Date.new(2026, 6, 10), amount: amount, **attrs)
  def invoice_body(**line) = { contact_id: @acme.id, approve: true, lines: [ { description: "Work", quantity: 1, unit_amount: "100", account_id: @sales.id }.merge(line) ] }
  HUGE = ("1" * 400).freeze

  # ── A voided document is out of the books: nothing can be settled against or linked to it ──

  test "a voided invoice takes no payment, by hand or from a statement line" do
    @invoice.void!
    api_post "/payments", { document_id: @invoice.id, amount: "250" }
    assert_refused "invalid", /voided/
    api_post "/bank_transactions/#{line(250).id}/match", { document_id: @invoice.id }
    assert_refused "invalid", /voided/
    assert_equal [ 0, 0 ], [ @ar.reload.balance, @bank.account.reload.balance ]
  end

  test "a statement line can't be linked to a voided expense or transfer" do
    expense = create_expense(@org, vendor: "Landlord", amount: 900, category: @rent, bank_account: @bank, date: Date.new(2026, 6, 10))
    expense.void!
    out = line(-900)
    api_post "/bank_transactions/#{out.id}/match", { document_id: expense.id }
    assert_refused "invalid", /voided/
    assert_equal "unmatched", out.reload.status

    transfer = @org.documents.create!(date: Date.new(2026, 6, 10), total: 900, documentable: Transfer.new(from_bank_account: @bank, to_bank_account: @savings))
    transfer.void!
    api_post "/bank_transactions/#{out.id}/transfer", { transfer_document_id: transfer.id }
    assert_refused "invalid", /voided/
  end

  # ── Amounts have a ceiling: a number with hundreds of digits is Infinity in the ledger ──

  test "an amount beyond any real money is refused everywhere one is taken" do
    assert_no_difference -> { Document.count } do
      api_post "/invoices", invoice_body(unit_amount: HUGE)
      assert_refused "invalid"
      api_post "/invoices", invoice_body(quantity: HUGE)
      assert_refused "invalid"
      api_post "/transfers", { total: HUGE, from_bank_account_id: @bank.id, to_bank_account_id: @savings.id }
      assert_refused "invalid"
      api_post "/journal_entries", { narrative: "Big", lines: [ { account_id: @rent.id, debit: HUGE }, { account_id: @ap.id, credit: HUGE } ] }
      assert_refused "invalid"
    end
    api_post "/payments", { document_id: @invoice.id, amount: HUGE }
    assert_refused "invalid"
    assert @sales.reload.balance.finite?
  end

  # ── Email ──

  test "an email goes to a handful of people, not a mailing list" do
    assert_no_enqueued_emails do
      api_post "/invoices/#{@invoice.id}/send_email", { to: (1..11).map { |i| "person#{i}@example.com" } }
    end
    assert_refused "invalid", /at most 10/
  end

  test "running a recurring invoice that emails counts as sending, and the cap is the person's, not the token's" do
    recurring = @org.recurring_invoices.create!(client_name: "Acme", contact: @acme, receivable_account: @ar, frequency: "monthly", interval: 1, next_run_on: Date.current,
                                                email_on_generate: true, line_items_attributes: [ { description: "Retainer", quantity: 1, unit_amount: 500, account_id: @sales.id } ])
    keys = []
    stub_method(Rails.cache, :increment, ->(key, *, **) { keys << key.to_s; key.to_s.include?("api-sending") ? 10_000 : 1 }) do
      assert_no_difference -> { Document.count } do
        api_post "/recurring_invoices/#{recurring.id}/run"
      end
      assert_refused "rate_limited", status: :too_many_requests
      api_post "/invoices/#{@invoice.id}/send_email", { to: "billing@acme.example" }, token: ApiToken.issue!(user: users(:one), name: "Another", scope: "write")
    end
    sending = keys.select { |key| key.include?("api-sending") }
    assert_equal 1, sending.uniq.size, "two tokens of one person share the cap: #{sending.inspect}"
  end

  # ── Asking twice, at once ──

  test "a request whose twin is still being done is told to wait, not done again" do
    write_token.idempotency_keys.create!(key: "busy", fingerprint: "x", status: 0, body: "")
    assert_no_difference -> { Document.count } do
      api_post "/invoices", invoice_body, headers: { "Idempotency-Key" => "busy" }
    end
    assert_refused "idempotency_in_progress", status: :conflict
  end

  test "a request that fails leaves its key free to try again" do
    api_post "/invoices", invoice_body(account_id: nil), headers: { "Idempotency-Key" => "again" }
    assert_refused "invalid"
    assert_equal 0, write_token.idempotency_keys.count
    api_post "/invoices", invoice_body, headers: { "Idempotency-Key" => "again" }
    assert_response :created
    assert_equal [ 201 ], write_token.idempotency_keys.pluck(:status)
  end

  # ── Input that used to crash, or be quietly changed ──

  test "an amount that isn't one, on a match or an allocation, is refused" do
    waiting = line(250)
    api_post "/bank_transactions/#{waiting.id}/match", { document_id: @invoice.id, amount: "abc" }
    assert_refused "invalid_parameter", /amount/, status: :bad_request
    api_post "/bank_transactions/#{waiting.id}/allocate", { allocations: [ { document_id: @invoice.id, amount: "abc" } ] }
    assert_refused "invalid_parameter", /amount/, status: :bad_request
  end

  test "a contact or tax rate a bank rule uses can't be removed" do
    rate = @org.tax_rates.create!(name: "GST", rate: "0.1")
    landlord = @org.contacts.create!(name: "Landlord", kind: "vendor")
    @org.bank_rules.create!(name: "Rent", amount_sign: "out", action_kind: "Expense", account: @rent, contact: landlord, tax_rate: rate,
                            conditions_attributes: [ { field: "payee", operator: "contains", value: "x" } ])
    api_delete "/contacts/#{landlord.id}"
    assert_refused "invalid", /bank rules/
    api_delete "/tax_rates/#{rate.id}"
    assert_refused "invalid", /bank rules/
    assert Contact.exists?(landlord.id)
  end

  test "a date that isn't one is refused, not turned into today" do
    api_post "/invoices", invoice_body.merge(date: "2026-02-31")
    assert_refused "invalid_parameter", /date/, status: :bad_request
    api_post "/invoices", invoice_body.merge(due_date: "next week")
    assert_refused "invalid_parameter", /due_date/, status: :bad_request
    api_post "/payments", { document_id: @invoice.id, amount: "10", paid_on: "10/06/2026" }
    assert_refused "invalid_parameter", /paid_on/, status: :bad_request
    api_post "/bank_statements", { bank_account_id: @bank.id, lines: [ { date: "yesterday", amount: "1" } ] }
    assert_refused "invalid_parameter", /date/, status: :bad_request
  end

  test "a field of the wrong shape is refused, not dropped" do
    api_post "/invoices", invoice_body.merge(reference: { a: 1 })
    assert_refused "invalid_parameter", /reference/, status: :bad_request
    api_post "/invoices", invoice_body(tracking_option_ids: "5")
    assert_refused "invalid_parameter", /tracking_option_ids/, status: :bad_request
    api_post "/invoices", invoice_body(description: [ "x" ])
    assert_refused "invalid_parameter", /description/, status: :bad_request
    api_post "/invoices", { contact_id: @acme.id, lines: "none" }
    assert_refused "invalid_parameter", /lines/, status: :bad_request
    api_post "/invoices", { contact_id: @acme.id, lines: Array.new(501) { { description: "x", unit_amount: "1", account_id: @sales.id } } }
    assert_refused "invalid_parameter", /at most 500/, status: :bad_request
  end

  # ── Every write leaves a line in the history ──

  test "rules, rates, tracking, budgets and recurring invoices are in the history" do
    api_post "/bank_rules", { name: "Rent", amount_sign: "out", action_kind: "Expense", account_id: @rent.id, contact_id: @acme.id, auto_apply: true, conditions: [ { field: "payee", operator: "contains", value: "x" } ] }
    api_patch "/bank_rules/#{json['id']}", { auto_apply: false }
    api_post "/tax_rates", { name: "GST", rate: "0.1" }
    api_post "/tracking_categories", { name: "Region" }
    api_post "/budgets", { name: "2027" }
    api_post "/recurring_invoices", { client_name: "Acme", frequency: "monthly", next_run_on: "2026-07-01", lines: [ { description: "x", unit_amount: "1", account_id: @sales.id } ] }

    by_type = AuditEvent.where(organization: @org).group_by(&:subject_type)
    assert_equal %w[created updated], by_type["BankRule"].sort_by(&:id).map(&:action)
    assert_equal [ true, false ], by_type["BankRule"].max_by(&:id).changed_fields["auto_apply"]
    %w[TaxRate TrackingCategory Budget RecurringInvoice].each { |type| assert_equal [ "created" ], by_type.fetch(type, []).map(&:action), type }
    assert by_type.values_at("BankRule", "TaxRate", "TrackingCategory", "Budget", "RecurringInvoice").flatten.all? { |event| event.actor.include?("via API token Writer") }
    assert_equal "Bank rules", by_type["BankRule"].first.kind
  end

  test "setting a statement line aside is in the history" do
    waiting = line(-5, payee: "Bank fee test")
    api_post "/bank_transactions/#{waiting.id}/ignore"
    event = AuditEvent.where(subject_type: "BankTransaction").last
    assert_equal [ "updated", [ "unmatched", "ignored" ] ], [ event.action, event.changed_fields["status"] ]
  end
end
