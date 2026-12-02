require "test_helper"

# The six kinds of document, each at its own address, read-only.
class Api::V1::DocumentsTest < ApiTestCase
  setup do
    travel_to Date.new(2026, 6, 15)
    @bank    = create_bank_account(@org, name: "Checking", code: "090")
    @savings = create_bank_account(@org, name: "Savings", code: "091", kind: "savings")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR", code: "120")
    @ap      = Plutus::Liability.create!(tenant: @org, name: "AP", code: "300")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @rent    = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @tax_due = Plutus::Liability.create!(tenant: @org, name: "Sales tax", code: "820")
    @gst     = @org.tax_rates.create!(name: "GST", rate: "0.1", liability_account: @tax_due)
    @klass   = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ])
    @north   = @klass.options.first
    @org.settings.update!(receivable_account: @ar, payable_account: @ap, bank_account: @bank)
    @acme    = @org.contacts.create!(name: "Acme Widgets", kind: "customer")
    @birch   = @org.contacts.create!(name: "Birch Co", kind: "customer")

    @paid    = invoice(@acme,  1000, Date.new(2026, 3, 5),  due: Date.new(2026, 4, 4), reference: "PO-7", memo: "March work",
                       lines: [ { description: "Consulting", quantity: 2, unit_amount: 500, account_id: @sales.id, tax_rate_id: @gst.id, tracking_option_ids: [ @north.id ] } ])
    @paid.payments.create!(organization: @org, amount: 1100, paid_on: Date.new(2026, 3, 20), bank_account: @bank, reference: "ACH 1")
    @partial = invoice(@acme,  400, Date.new(2026, 4, 1),  due: Date.new(2026, 5, 1))
    @partial.payments.create!(organization: @org, amount: 100, paid_on: Date.new(2026, 4, 10), bank_account: @bank)
    @overdue = invoice(@birch, 300, Date.new(2026, 4, 20), due: Date.new(2026, 5, 20))
    @open    = invoice(@birch, 250, Date.new(2026, 6, 1),  due: Date.new(2026, 7, 1))
    @draft   = invoice(@birch, 75,  Date.new(2026, 6, 10), due: Date.new(2026, 7, 10), state: "draft")
    @voided  = invoice(@acme,  60,  Date.new(2026, 2, 1),  due: Date.new(2026, 3, 1)).tap(&:void!)
  end

  def invoice(contact, amount, date, due:, state: "approved", lines: nil, **doc)
    @org.documents.create!(doc.merge(contact: contact, date: date, state: state,
      documentable: Invoice.new(client_name: contact.name, due_date: due, receivable_account: @ar),
      line_items_attributes: lines || [ { description: "Work", quantity: 1, unit_amount: amount, account_id: @sales.id } ]))
  end

  def ids = json.map { |d| d["id"] }

  test "an invoice in full: what it is, where it stands, its lines" do
    api_get "/invoices/#{@paid.id}"

    assert_response :success
    assert_equal({ "id" => @paid.id, "type" => "invoice", "number" => @paid.invoice.number, "date" => "2026-03-05", "due_date" => "2026-04-04",
                   "state" => "approved", "status" => "paid", "voided_at" => nil, "contact_id" => @acme.id, "name" => "Acme Widgets",
                   "reference" => "PO-7", "memo" => "March work", "subtotal" => "1000.00", "tax_amount" => "100.00", "total" => "1100.00",
                   "amount_paid" => "1100.00", "balance_due" => "0.00", "source" => "manual", "billable_to_id" => nil,
                   "sent_at" => nil, "receivable_account_id" => @ar.id, "shared" => false },
                 json.except("lines", "payments", "history", "attachments", "created_at", "updated_at"))
    assert_equal [ { "description" => "Consulting", "quantity" => "2.0000", "unit_amount" => "500.0000", "amount" => "1000.00", "tax_amount" => "100.00",
                     "account_id" => @sales.id, "tax_rate_id" => @gst.id, "tracking_option_ids" => [ @north.id ], "rebills_document_id" => nil } ],
                 json["lines"].map { |l| l.except("id") }
    assert_equal [ { "amount" => "1100.00", "paid_on" => "2026-03-20", "bank_account_id" => @bank.id, "reference" => "ACH 1" } ],
                 json["payments"].map { |p| p.slice("amount", "paid_on", "bank_account_id", "reference") }
    assert_includes json["history"].map { |e| e["action"] }, "created"
    assert_equal [], json["attachments"]
  end

  test "the list: newest first, with lines, without payments and history" do
    api_get "/invoices"

    assert_equal [ @draft, @open, @overdue, @partial, @paid, @voided ].map(&:id), ids
    assert_equal %w[draft open overdue partial paid voided], json.map { |d| d["status"] }
    assert json.all? { |d| d["lines"].is_a?(Array) && !d.key?("payments") && !d.key?("history") }
    assert_equal [ "300.00", "0.00" ], json.find { |d| d["id"] == @partial.id }.values_at("balance_due", "tax_amount")
    assert_equal "0.00", json.last["balance_due"], "a voided invoice is owed nothing"
  end

  test "the list by status, each agreeing with the status every document shows" do
    { "draft" => [ @draft ], "open" => [ @open ], "overdue" => [ @overdue ], "partial" => [ @partial ], "paid" => [ @paid ], "voided" => [ @voided ],
      "unpaid" => [ @open, @overdue, @partial ] }.each do |status, expected|
      api_get "/invoices", status: status
      assert_equal expected.map(&:id), ids, status
    end

    api_get "/invoices", status: "lost"
    assert_response :bad_request
  end

  test "the list by dates, contact, number and what changed" do
    api_get "/invoices", from: "2026-04-01", to: "2026-04-30"
    assert_equal [ @overdue.id, @partial.id ], ids
    api_get "/invoices", contact_id: @birch.id
    assert_equal [ @draft.id, @open.id, @overdue.id ], ids
    api_get "/invoices", number: @open.invoice.number
    assert_equal [ @open.id ], ids

    @open.update_columns(updated_at: Time.utc(2027, 1, 1))
    api_get "/invoices", updated_since: "2026-12-31T00:00:00Z"
    assert_equal [ @open.id ], ids

    api_get "/invoices", from: "April"
    assert_response :bad_request
    assert_match(/from/, json.dig("error", "message"))
  end

  test "the list is paged like any other" do
    api_get "/invoices", per_page: 2
    assert_equal 2, json.size
    assert_equal "6", response.headers["X-Total-Count"]
    assert_match(/rel="next"/, response.headers["Link"])
  end

  test "a bill" do
    bill = create_bill(@org, vendor: "Hostco", amount: 80, category: @rent, payable: @ap, date: Date.new(2026, 5, 2), state: "approved", billable_to: @acme)
    api_get "/bills/#{bill.id}"

    assert_equal [ "bill", "open", "Hostco", "80.00", "80.00", @ap.id, @acme.id, "2026-06-01" ],
                 json.values_at("type", "status", "name", "total", "balance_due", "payable_account_id", "billable_to_id", "due_date")
    api_get "/bills", status: "unpaid"
    assert_equal [ bill.id ], ids
    api_get "/invoices/#{bill.id}"
    assert_response :not_found, "a bill is not at an invoice's address"
  end

  test "an expense and a deposit name their bank account" do
    expense = create_expense(@org, vendor: "Landlord", amount: 900, category: @rent, bank_account: @bank, date: Date.new(2026, 5, 1))
    deposit = @org.documents.create!(date: Date.new(2026, 5, 3), contact_name: "Sponsor", documentable: Deposit.new(bank_account: @bank),
                                     line_items_attributes: [ { description: "Sponsorship", quantity: 1, unit_amount: 500, account_id: @sales.id } ])

    api_get "/expenses/#{expense.id}"
    assert_equal [ "expense", "paid", "Landlord", @bank.id, "900.00" ], json.values_at("type", "status", "name", "bank_account_id", "total")
    assert_not json.key?("balance_due")
    assert_equal 1, json["lines"].size

    api_get "/deposits"
    assert_equal [ [ deposit.id, "deposit", "received", @bank.id, "Sponsor" ] ], json.map { |d| d.values_at("id", "type", "status", "bank_account_id", "name") }

    api_get "/expenses", bank_account_id: @savings.id
    assert_equal [], json
    api_get "/expenses", bank_account_id: @bank.id
    assert_equal [ expense.id ], ids
  end

  test "a transfer names both accounts and has no lines" do
    transfer = @org.documents.create!(date: Date.new(2026, 5, 5), total: 100, documentable: Transfer.new(from_bank_account: @bank, to_bank_account: @savings))
    api_get "/transfers/#{transfer.id}"
    assert_equal [ "transfer", "posted", @bank.id, @savings.id, "100.00", [] ],
                 json.values_at("type", "status", "from_bank_account_id", "to_bank_account_id", "total", "lines")
  end

  test "a journal entry's lines are debits and credits" do
    journal = @org.documents.create!(date: Date.new(2026, 5, 31), documentable: JournalEntry.new(narrative: "Accrue rent", cash_basis: false,
      lines_attributes: [ { account_id: @rent.id, debit_amount: 900, memo: "May", tracking_option_ids: [ @north.id ] }, { account_id: @ap.id, credit_amount: 900 } ]))

    api_get "/journal_entries/#{journal.id}"
    assert_equal [ "journal_entry", "posted", "Accrue rent", false, "900.00" ], json.values_at("type", "status", "narrative", "cash_basis", "total")
    assert_equal [ { "account_id" => @rent.id, "debit" => "900.00", "credit" => "0.00", "memo" => "May", "tracking_option_ids" => [ @north.id ] },
                   { "account_id" => @ap.id, "debit" => "0.00", "credit" => "900.00", "memo" => nil, "tracking_option_ids" => [] } ],
                 json["lines"].map { |l| l.except("id") }
    api_get "/journal_entries"
    assert_equal [ journal.id ], ids
  end

  test "nothing of another organization's is served" do
    their_ar    = Plutus::Asset.create!(tenant: stranger_org, name: "AR")
    their_sales = Plutus::Revenue.create!(tenant: stranger_org, name: "Sales")
    stranger_org.settings.update!(invoice_prefix: "THEIRS-")
    theirs = create_invoice(stranger_org, client_name: "Them", amount: 5, receivable: their_ar, revenue: their_sales)

    api_get "/invoices/#{theirs.id}"
    assert_response :not_found
    api_get "/invoices"
    assert_not_includes ids, theirs.id
  end

  test "a share link's token is never in an invoice" do
    @open.start_sharing!
    api_get "/invoices/#{@open.id}"
    assert_no_match(/#{@open.share.token}/, response.body)
    assert_equal true, json["shared"]
  end

  test "a long list costs a fixed number of queries" do
    queries = ->(&block) { n = 0; cb = ->(*, payload) { n += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }; ActiveSupport::Notifications.subscribed(cb, "sql.active_record", &block); n }
    few = queries.call { api_get "/invoices" }
    8.times { |i| invoice(@acme, 10 + i, Date.new(2026, 6, 2), due: Date.new(2026, 7, 2)).payments.create!(organization: @org, amount: 1, paid_on: Date.new(2026, 6, 3), bank_account: @bank) }
    many = queries.call { api_get "/invoices" }
    assert_operator many, :<=, few + 2, "#{few} queries for 6 invoices, #{many} for 14"
  end
end
