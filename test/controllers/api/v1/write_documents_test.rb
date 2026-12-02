require "test_helper"

# Stage 8: making, changing, approving, voiding and deleting documents.
class Api::V1::WriteDocumentsTest < ApiTestCase
  setup do
    travel_to Date.new(2026, 6, 15)
    @bank    = create_bank_account(@org, name: "Checking", code: "090")
    @savings = create_bank_account(@org, name: "Savings", code: "091", kind: "savings")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @rent    = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @gst     = @org.tax_rates.create!(name: "GST", rate: "0.1", liability_account: Plutus::Liability.create!(tenant: @org, name: "Sales tax", code: "820"))
    @klass   = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ])
    @north   = @klass.options.first
    @org.settings.update!(receivable_account: @ar, payable_account: @ap, bank_account: @bank)
    @acme     = @org.contacts.create!(name: "Acme Widgets", kind: "customer")
    @landlord = @org.contacts.create!(name: "Landlord", kind: "vendor")
  end

  def line(**attrs) = { description: "Consulting", quantity: 2, unit_amount: "500", account_id: @sales.id }.merge(attrs)
  def invoice_body(**attrs) = { contact_id: @acme.id, date: "2026-06-01", lines: [ line ] }.merge(attrs)
  def document = @org.documents.find(json["id"])
  def balance(account) = account.reload.balance

  # ── Invoices: draft, approve, change, void, delete ──

  test "an invoice is made as a draft: numbered, due in 30 days, posting nothing" do
    api_post "/invoices", invoice_body(reference: "PO-7", memo: "June work", lines: [ line(tax_rate_id: @gst.id, tracking_option_ids: [ @north.id ]) ])

    assert_response :created
    assert_equal [ "invoice", "draft", "draft", @org.settings.invoice_prefix + "0001", "2026-06-01", "2026-07-01", "Acme Widgets", "PO-7", "1000.00", "100.00", "1100.00" ],
                 json.values_at("type", "state", "status", "number", "date", "due_date", "name", "reference", "subtotal", "tax_amount", "total")
    assert_equal [ [ "Consulting", "1000.00", @gst.id, [ @north.id ] ] ], json["lines"].map { |l| l.values_at("description", "amount", "tax_rate_id", "tracking_option_ids") }
    assert_equal @ar.id, json["receivable_account_id"]
    assert_equal "http://www.example.com/api/v1/invoices/#{json['id']}", response.headers["Location"]
    assert_equal 0, balance(@ar), "a draft is not on the ledger"
    assert_includes json["history"].map { |e| e["action"] }, "created"
  end

  test "approve: true makes it and approves it in one step" do
    api_post "/invoices", invoice_body(approve: true)
    assert_response :created
    assert_equal [ "approved", "open" ], json.values_at("state", "status")
    assert_equal 1000, balance(@ar)
  end

  test "a draft is approved at its own address, once" do
    api_post "/invoices", invoice_body
    id = json["id"]

    api_post "/invoices/#{id}/approve"
    assert_response :success
    assert_equal "approved", json["state"]
    assert_equal 1000, balance(@ar)

    api_post "/invoices/#{id}/approve"
    assert_refused "invalid", /already approved/
    assert_equal 1000, balance(@ar)
  end

  test "an invoice needs what the form needs" do
    api_post "/invoices", { date: "2026-06-01", approve: true, lines: [] }
    assert_refused "invalid"
    assert_no_difference -> { Document.count } do
      api_post "/invoices", invoice_body(approve: true, lines: [ line(account_id: nil) ])
    end
    assert_refused "invalid"

    @org.settings.update!(receivable_account: nil)
    api_post "/invoices", invoice_body
    assert_refused "invalid", /Accounts Receivable/
  end

  test "a customer may be named instead of pointed at: found, or made" do
    api_post "/invoices", invoice_body(contact_id: nil, contact_name: "acme widgets")
    assert_equal @acme.id, json["contact_id"]
    assert_difference -> { Contact.count }, 1 do
      api_post "/invoices", invoice_body(contact_id: nil, contact_name: "Brand New Co")
    end
    assert_equal "Brand New Co", json["name"]
  end

  test "an update changes what is sent; lines sent replace the lines, by id where given" do
    api_post "/invoices", invoice_body(approve: true, lines: [ line, line(description: "Travel", quantity: 1, unit_amount: "80") ])
    id, (kept, _dropped) = json["id"], json["lines"]

    api_patch "/invoices/#{id}", { memo: "Revised", due_date: "2026-08-01" }
    assert_response :success
    assert_equal [ "Revised", "2026-08-01", 2 ], [ json["memo"], json["due_date"], json["lines"].size ], "lines not sent are left alone"

    api_patch "/invoices/#{id}", { lines: [ { id: kept["id"], unit_amount: "600" }, line(description: "Hosting", quantity: 1, unit_amount: "50") ] }
    assert_response :success
    assert_equal [ [ kept["id"], "Consulting", "1200.00" ], [ "Hosting", "50.00" ] ], [ json["lines"].first.values_at("id", "description", "amount"), json["lines"].last.values_at("description", "amount") ]
    assert_equal "1250.00", json["total"]
    assert_equal 1250, balance(@ar), "the ledger was reposted"
    assert_includes json["history"].map { |e| e["action"] }, "edited"
  end

  test "an update can approve too; a line id that isn't this document's is refused" do
    api_post "/invoices", invoice_body
    id = json["id"]
    other = create_invoice(@org, client_name: "Other", amount: 5, receivable: @ar, revenue: @sales)

    api_patch "/invoices/#{id}", { lines: [ { id: other.line_items.first.id, unit_amount: "1" } ] }
    assert_response :not_found
    assert_equal BigDecimal("5"), other.reload.total

    api_patch "/invoices/#{id}", { memo: "Ready", approve: true }
    assert_equal [ "approved", "Ready" ], json.values_at("state", "memo")
  end

  test "void undoes it and keeps it; a draft or a voided one can't be voided or changed" do
    api_post "/invoices", invoice_body(approve: true)
    id = json["id"]
    Payment.create!(organization: @org, document_id: id, amount: 400, paid_on: Date.new(2026, 6, 5), bank_account: @bank)

    api_post "/invoices/#{id}/void"
    assert_response :success
    assert_equal [ "voided", "0.00" ], json.values_at("status", "balance_due")
    assert_equal [ 0, 0 ], [ balance(@ar), balance(@bank.account) ]
    assert_empty json["payments"]

    api_post "/invoices/#{id}/void"
    assert_refused "invalid"
    api_patch "/invoices/#{id}", { memo: "No" }
    assert_refused "invalid", /voided/

    api_post "/invoices", invoice_body
    api_post "/invoices/#{json['id']}/void"
    assert_refused "invalid", /draft/
  end

  test "delete removes one nothing is settled against" do
    api_post "/invoices", invoice_body(approve: true)
    id = json["id"]
    payment = Payment.create!(organization: @org, document_id: id, amount: 400, paid_on: Date.new(2026, 6, 5), bank_account: @bank)

    api_delete "/invoices/#{id}"
    assert_refused "invalid", /void it first/
    payment.unwind!
    api_delete "/invoices/#{id}"
    assert_response :no_content
    assert_not Document.exists?(id)
    assert_equal 0, balance(@ar)
  end

  test "the lock date holds for the API as for the pages" do
    @org.settings.update!(lock_date: Date.new(2026, 5, 31))
    api_post "/invoices", invoice_body(date: "2026-05-20", approve: true)
    assert_refused "invalid", /locked/

    old = create_invoice(@org, client_name: "Acme", contact: @acme, amount: 10, receivable: @ar, revenue: @sales, date: Date.new(2026, 6, 2), state: "approved")
    @org.settings.update!(lock_date: Date.new(2026, 6, 10))
    api_patch "/invoices/#{old.id}", { memo: "Changed" }
    assert_refused "invalid", /locked/
    api_post "/invoices/#{old.id}/void"
    assert_refused "invalid", /locked/
    api_delete "/invoices/#{old.id}"
    assert_refused "invalid", /locked/
  end

  test "nothing new posts to an archived account" do
    @sales.update!(archived_at: Time.current)
    api_post "/invoices", invoice_body
    assert_refused "invalid", /archived/
  end

  test "what is fixed can't be sent: the control account, the state, totals" do
    [ { receivable_account_id: @sales.id }, { state: "approved" }, { total: "5" }, { voided_at: nil }, { source: "xero_import" } ].each do |extra|
      api_post "/invoices", invoice_body(**extra)
      assert_refused "invalid_parameter", /Unknown field/, status: :bad_request
    end
    api_post "/invoices", invoice_body(lines: [ line(amount: "1") ])
    assert_refused "invalid_parameter", /lines.*amount/, status: :bad_request
  end

  test "nothing of another organization's can be put on a document" do
    their_account = Plutus::Revenue.create!(tenant: stranger_org, name: "Theirs")
    their_contact = stranger_org.contacts.create!(name: "Them")
    their_tax     = stranger_org.tax_rates.create!(name: "VAT", rate: "0.2")
    their_option  = stranger_org.tracking_categories.create!(name: "Zone", options_attributes: [ { name: "X" } ]).options.first
    their_bank    = create_bank_account(stranger_org, name: "Their bank")

    [ invoice_body(lines: [ line(account_id: their_account.id) ]), invoice_body(contact_id: their_contact.id),
      invoice_body(lines: [ line(tax_rate_id: their_tax.id) ]), invoice_body(lines: [ line(tracking_option_ids: [ their_option.id ]) ]) ].each_with_index do |body, i|
      assert_no_difference -> { Document.count }, "case #{i}" do
        api_post "/invoices", body
      end
      assert_includes [ 404, 422 ], response.status, "case #{i}: #{response.body.first(120)}"
    end
    api_post "/expenses", { contact_id: @landlord.id, bank_account_id: their_bank.id, lines: [ line(account_id: @rent.id) ] }
    assert_includes [ 404, 422 ], response.status
    assert_equal 0, stranger_org.documents.count
  end

  # ── The other kinds ──

  test "a bill: drafted, flagged for a customer, approved" do
    api_post "/bills", { contact_id: @landlord.id, date: "2026-06-02", number: "B-77", billable_to_id: @acme.id, approve: true,
                         lines: [ line(description: "Hosting", quantity: 1, unit_amount: "80", account_id: @rent.id) ] }

    assert_response :created
    assert_equal [ "bill", "open", "B-77", "Landlord", "80.00", @ap.id, @acme.id, "2026-07-02" ],
                 json.values_at("type", "status", "number", "name", "total", "payable_account_id", "billable_to_id", "due_date")
    assert_equal 80, balance(@ap)
  end

  test "an expense posts at once from the bank account named, or the usual one" do
    api_post "/expenses", { contact_name: "Landlord", date: "2026-06-03", bank_account_id: @savings.id, memo: "June rent",
                            lines: [ line(description: "Rent", quantity: 1, unit_amount: "900", account_id: @rent.id) ] }
    assert_response :created
    assert_equal [ "expense", "paid", @savings.id, @landlord.id, "900.00" ], json.values_at("type", "status", "bank_account_id", "contact_id", "total")
    assert_equal(-900, balance(@savings.account))

    api_post "/expenses", { contact_id: @landlord.id, lines: [ line(account_id: @rent.id) ] }
    assert_equal [ @bank.id, "2026-06-15" ], json.values_at("bank_account_id", "date")

    api_post "/expenses", { lines: [ line(account_id: @rent.id) ] }
    assert_refused "invalid"
    api_post "/expenses", { contact_id: @landlord.id, approve: true, lines: [ line(account_id: @rent.id) ] }
    assert_response :created, "approve is harmless on what posts anyway"
  end

  test "a deposit" do
    api_post "/deposits", { contact_name: "Sponsor", date: "2026-06-04", lines: [ line(description: "Sponsorship", quantity: 1, unit_amount: "500") ] }
    assert_response :created
    assert_equal [ "deposit", "received", @bank.id, "500.00" ], json.values_at("type", "status", "bank_account_id", "total")
    assert_equal 500, balance(@bank.account)
  end

  test "a transfer has an amount and two accounts, and no lines" do
    api_post "/transfers", { date: "2026-06-05", total: "250", from_bank_account_id: @bank.id, to_bank_account_id: @savings.id, memo: "Top up" }
    assert_response :created
    assert_equal [ "transfer", "250.00", @bank.id, @savings.id ], json.values_at("type", "total", "from_bank_account_id", "to_bank_account_id")
    assert_equal [ -250, 250 ], [ balance(@bank.account), balance(@savings.account) ]

    api_patch "/transfers/#{json['id']}", { total: "300" }
    assert_equal "300.00", json["total"]
    assert_equal 300, balance(@savings.account)

    api_post "/transfers", { total: "10", from_bank_account_id: @bank.id, to_bank_account_id: @bank.id }
    assert_refused "invalid"
    api_post "/transfers", { total: "10", from_bank_account_id: @bank.id, to_bank_account_id: @savings.id, lines: [ line ] }
    assert_refused "invalid_parameter", status: :bad_request
  end

  test "a journal entry's lines are debits and credits, and must balance" do
    api_post "/journal_entries", { date: "2026-06-30", narrative: "Accrue rent", cash_basis: false,
                                   lines: [ { account_id: @rent.id, debit: "900", memo: "June", tracking_option_ids: [ @north.id ] }, { account_id: @ap.id, credit: "900" } ] }
    assert_response :created
    assert_equal [ "journal_entry", "Accrue rent", false, "900.00" ], json.values_at("type", "narrative", "cash_basis", "total")
    assert_equal [ [ @rent.id, "900.00", "0.00", [ @north.id ] ], [ @ap.id, "0.00", "900.00", [] ] ], json["lines"].map { |l| l.values_at("account_id", "debit", "credit", "tracking_option_ids") }
    assert_equal [ 900, 900 ], [ balance(@rent), balance(@ap) ]
    id, first = json["id"], json["lines"].first

    api_patch "/journal_entries/#{id}", { lines: [ { id: first["id"], debit: "950" }, { account_id: @ap.id, credit: "950" } ] }
    assert_response :success
    assert_equal [ 950, 950 ], [ balance(@rent), balance(@ap) ]

    api_post "/journal_entries", { narrative: "Lopsided", lines: [ { account_id: @rent.id, debit: "900" }, { account_id: @ap.id, credit: "800" } ] }
    assert_refused "invalid"
  end

  test "another kind's document is not at this address to change" do
    expense = create_expense(@org, vendor: "Landlord", amount: 5, category: @rent, bank_account: @bank)
    api_patch "/invoices/#{expense.id}", { memo: "x" }
    assert_response :not_found
    api_delete "/invoices/#{expense.id}"
    assert_response :not_found
    api_post "/invoices/#{expense.id}/void"
    assert_response :not_found
  end

  # ── Payments ──

  test "a payment is recorded against an invoice and removed again" do
    api_post "/invoices", invoice_body(approve: true)
    id = json["id"]

    api_post "/payments", { document_id: id, amount: "400", paid_on: "2026-06-10", reference: "ACH 1" }
    assert_response :created
    payment = json
    assert_equal [ id, "invoice", "received", "400.00", "2026-06-10", @bank.id, "ACH 1" ],
                 payment.values_at("document_id", "document_type", "direction", "amount", "paid_on", "bank_account_id", "reference")
    assert_equal [ 600, 400 ], [ balance(@ar), balance(@bank.account) ]
    api_get "/invoices/#{id}"
    assert_equal [ "partial", "600.00" ], json.values_at("status", "balance_due")

    api_post "/payments", { document_id: id, amount: "700", paid_on: "2026-06-11" }
    assert_refused "invalid"

    api_delete "/payments/#{payment['id']}"
    assert_response :no_content
    assert_equal [ 1000, 0 ], [ balance(@ar), balance(@bank.account) ]
  end

  test "a payment needs a document that takes payments, of this organization" do
    api_post "/invoices", invoice_body
    api_post "/payments", { document_id: json["id"], amount: "10", paid_on: "2026-06-10" }
    assert_refused "invalid"

    their_ar, their_sales = Plutus::Asset.create!(tenant: stranger_org, name: "AR"), Plutus::Revenue.create!(tenant: stranger_org, name: "Sales")
    stranger_org.settings.update!(invoice_prefix: "T-")
    theirs = create_invoice(stranger_org, client_name: "Them", amount: 50, receivable: their_ar, revenue: their_sales, state: "approved")
    api_post "/payments", { document_id: theirs.id, amount: "10", paid_on: "2026-06-10" }
    assert_response :not_found
    api_post "/payments", { amount: "10" }
    assert_refused "invalid_parameter", /document_id/, status: :bad_request
  end

  # ── Asking twice ──

  test "the same request with the same Idempotency-Key is answered once" do
    headers = { "Idempotency-Key" => "abc-123" }
    api_post "/invoices", invoice_body(approve: true), headers: headers
    first = json

    assert_no_difference -> { Document.count } do
      api_post "/invoices", invoice_body(approve: true), headers: headers
    end
    assert_response :created
    assert_equal first["id"], json["id"]
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal 1000, balance(@ar)

    api_post "/invoices", invoice_body(approve: true, memo: "Different"), headers: headers
    assert_refused "idempotency_key_reused"

    assert_difference -> { Document.count }, 1 do
      api_post "/invoices", invoice_body(approve: true), headers: { "Idempotency-Key" => "another" }
    end
  end

  test "a refused request is not remembered: fixing it and trying again works" do
    headers = { "Idempotency-Key" => "retry-1" }
    api_post "/invoices", invoice_body(approve: true, lines: []), headers: headers
    assert_refused "invalid"
    api_post "/invoices", invoice_body(approve: true, lines: []), headers: headers
    assert_refused "invalid"
    assert_nil response.headers["Idempotent-Replayed"]
  end

  # ── The record ──

  test "a document's own history says it came through the API" do
    api_post "/invoices", invoice_body(approve: true)
    created = json["history"].find { |e| e["action"] == "created" }
    assert_equal "User One via API token Writer", created["by"]
    assert_match(/via API token Writer/, AuditEvent.where(subject_type: "Document").last.actor)
  end
end
