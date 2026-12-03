require "test_helper"

# Stage 7: making and changing contacts, accounts, tax rates, tracking and bank accounts.
class Api::V1::WriteReferenceTest < ApiTestCase
  setup do
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @rent  = Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    @owed  = Plutus::Liability.create!(tenant: @org, name: "Sales tax", code: "820")
    @acme  = @org.contacts.create!(name: "Acme", kind: "customer", email: "old@acme.example")
  end

  # ── What every write shares ──

  test "a read token may not write, and nothing changes" do
    assert_no_difference -> { Contact.count } do
      api_post "/contacts", { name: "Birch" }, token: @api_token
    end
    assert_refused "forbidden", /read-only/, status: :forbidden
    api_patch "/contacts/#{@acme.id}", { name: "Changed" }, token: @api_token
    assert_response :forbidden
    api_delete "/contacts/#{@acme.id}", token: @api_token
    assert_response :forbidden
    assert_equal "Acme", @acme.reload.name
  end

  test "create answers 201 with the record and where it lives" do
    api_post "/contacts", { name: "Birch Co", kind: "vendor", email: "ap@birch.example", city: "Portland" }

    assert_response :created
    contact = @org.contacts.find_by!(name: "Birch Co")
    assert_equal [ contact.id, "vendor", "ap@birch.example", "Portland" ], json.values_at("id", "kind", "email", "city")
    assert_equal "http://www.example.com/api/v1/contacts/#{contact.id}", response.headers["Location"]
  end

  test "the fields may be sent bare or under the record's name" do
    api_post "/contacts", { contact: { name: "Wrapped" } }
    assert_response :created
    assert @org.contacts.exists?(name: "Wrapped")
  end

  test "what the model refuses is a 422 naming the fields" do
    api_post "/contacts", { name: "", kind: "enemy", email: "not-an-email" }

    assert_refused "invalid", /Name can't be blank/
    assert_equal %w[email kind name], json.dig("error", "fields").keys.sort
    assert_equal [ "can't be blank" ], json.dig("error", "fields", "name")
  end

  test "a field that doesn't exist is refused, not dropped" do
    assert_no_difference -> { Contact.count } do
      api_post "/contacts", { name: "Birch", emial: "typo@example.com", organization_id: 1 }
    end
    assert_refused "invalid_parameter", /emial, organization_id/, status: :bad_request
  end

  test "a body that isn't JSON, or is empty, is a 400" do
    post "/api/v1/contacts", params: "{not json", headers: { "Authorization" => "Bearer #{write_token.plaintext}", "Content-Type" => "application/json" }
    assert_refused "invalid_parameter", /JSON/, status: :bad_request
    api_post "/contacts", {}
    assert_refused "invalid_parameter", status: :bad_request
  end

  test "a write is in the history under the token's person, naming the token" do
    api_patch "/contacts/#{@acme.id}", { email: "new@acme.example" }

    event = AuditEvent.where(subject_type: "Contact", action: "updated").last
    assert_equal "User One (one@example.com) via API token Writer", event.actor
    assert_equal [ "old@acme.example", "new@acme.example" ], event.changed_fields["email"]
  end

  # ── Contacts ──

  test "a contact is changed in part and removed" do
    api_patch "/contacts/#{@acme.id}", { phone: "555-0100" }
    assert_response :success
    assert_equal [ "Acme", "555-0100", "old@acme.example" ], json.values_at("name", "phone", "email")

    api_delete "/contacts/#{@acme.id}"
    assert_response :no_content
    assert_not Contact.exists?(@acme.id)
  end

  test "a contact with documents can't be removed" do
    ar = Plutus::Asset.create!(tenant: @org, name: "AR")
    create_invoice(@org, contact: @acme, client_name: "Acme", amount: 10, receivable: ar, revenue: @sales)
    api_delete "/contacts/#{@acme.id}"
    assert_refused "invalid", /documents/
    assert Contact.exists?(@acme.id)
  end

  test "another organization's contact is not there to change" do
    theirs = stranger_org.contacts.create!(name: "Theirs")
    api_patch "/contacts/#{theirs.id}", { name: "Mine" }
    assert_response :not_found
    api_delete "/contacts/#{theirs.id}"
    assert_response :not_found
    assert_equal "Theirs", theirs.reload.name
  end

  # ── Accounts ──

  test "an account is added by type" do
    api_post "/accounts", { type: "expense", name: "Software", code: "455", description: "Subscriptions" }

    assert_response :created
    account = @org.plutus_accounts.find_by!(code: "455")
    assert_kind_of Plutus::Expense, account
    assert_equal [ "expense", "Software", "Subscriptions", false ], json.values_at("type", "name", "description", "archived")

    api_post "/accounts", { type: "imaginary", name: "Nope" }
    assert_refused "invalid", /Type/
    api_post "/accounts", { type: "expense", name: "" }
    assert_refused "invalid"
  end

  test "an account's name, code and section change; its type never" do
    api_patch "/accounts/#{@rent.id}", { name: "Rent and rates", code: "401", report_section: "cost_of_sales" }
    assert_response :success
    assert_equal [ "Rent and rates", "401", "cost_of_sales" ], json.values_at("name", "code", "report_section")

    api_patch "/accounts/#{@rent.id}", { type: "revenue" }
    assert_refused "invalid_parameter", /type/, status: :bad_request
    api_patch "/accounts/#{@rent.id}", { report_section: "income" }
    assert_refused "invalid", /section/i
  end

  test "an account is archived and restored; one still depended on is refused" do
    api_patch "/accounts/#{@rent.id}", { archived: true }
    assert_response :success
    assert_equal true, json["archived"]
    assert @rent.reload.archived?
    api_patch "/accounts/#{@rent.id}", { archived: false }
    assert_equal false, json["archived"]

    @org.tax_rates.create!(name: "GST", rate: "0.1", liability_account: @owed)
    api_patch "/accounts/#{@owed.id}", { archived: true }
    assert_refused "invalid", /tax rate/i
    assert_not @owed.reload.archived?
  end

  test "a bank account's ledger side is changed under bank accounts" do
    bank = create_bank_account(@org, name: "Checking", code: "090")
    api_patch "/accounts/#{bank.account_id}", { name: "Renamed" }
    assert_refused "invalid", /bank account/i
    assert_equal "Checking", bank.reload.name
  end

  # ── Tax rates ──

  test "a tax rate is made, changed and removed" do
    api_post "/tax_rates", { name: "GST", rate: "0.1", liability_account_id: @owed.id }
    assert_response :created
    rate = @org.tax_rates.find_by!(name: "GST")
    assert_equal [ "0.1000", @owed.id ], json.values_at("rate", "liability_account_id")

    api_patch "/tax_rates/#{rate.id}", { rate: "0.125" }
    assert_equal "0.1250", json["rate"]
    api_delete "/tax_rates/#{rate.id}"
    assert_response :no_content
  end

  test "a tax rate can't point at another organization's account" do
    theirs = Plutus::Liability.create!(tenant: stranger_org, name: "Their tax")
    api_post "/tax_rates", { name: "GST", rate: "0.1", liability_account_id: theirs.id }
    assert_refused "invalid", /organization/
  end

  # ── Tracking ──

  test "a tracking category is made with options, then its options change" do
    api_post "/tracking_categories", { name: "Region", options: [ { name: "North" }, { name: "South" } ] }
    assert_response :created
    category = @org.tracking_categories.find_by!(name: "Region")
    north, south = json["options"]
    assert_equal %w[North South], [ north["name"], south["name"] ]

    api_patch "/tracking_categories/#{category.id}", { name: "Area", options: [ { id: north["id"], name: "Up north" }, { id: south["id"], active: false }, { name: "East" } ] }
    assert_response :success
    assert_equal "Area", json["name"]
    assert_equal [ [ "East", true ], [ "South", false ], [ "Up north", true ] ], json["options"].map { |o| o.values_at("name", "active") }
  end

  test "a tracking category in use is deactivated, not removed" do
    category = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" } ])
    ar = Plutus::Asset.create!(tenant: @org, name: "AR")
    @org.documents.create!(date: Date.current, documentable: Invoice.new(client_name: "Acme", due_date: Date.current, receivable_account: ar),
      line_items_attributes: [ { description: "x", quantity: 1, unit_amount: 10, account_id: @sales.id, tracking_option_ids: [ category.options.first.id ] } ])

    api_delete "/tracking_categories/#{category.id}"
    assert_refused "invalid", /in use/
    api_patch "/tracking_categories/#{category.id}", { active: false }
    assert_equal false, json["active"]

    unused = @org.tracking_categories.create!(name: "Spare")
    api_delete "/tracking_categories/#{unused.id}"
    assert_response :no_content
  end

  # ── Bank accounts ──

  test "a bank account is made with its ledger account, changed, archived" do
    api_post "/bank_accounts", { name: "Savings", code: "092", kind: "savings", institution: "First Bank", last_four: "9876" }
    assert_response :created
    bank = @org.bank_accounts.joins(:account).find_by!(plutus_accounts: { code: "092" })
    assert_equal [ "Savings", "savings", "First Bank", "9876", bank.account_id ], json.values_at("name", "kind", "institution", "last_four", "account_id")

    api_patch "/bank_accounts/#{bank.id}", { name: "Rainy day" }
    assert_equal "Rainy day", json["name"]
    api_patch "/bank_accounts/#{bank.id}", { archived: true }
    assert_equal true, json["archived"]
    assert bank.reload.account.archived?, "its ledger account goes with it"

    api_post "/bank_accounts", { name: "Odd", kind: "piggy" }
    assert_refused "invalid"
    api_patch "/bank_accounts/#{bank.id}", { feed_account_id: "ACT-1" }
    assert_refused "invalid_parameter", status: :bad_request
  end
end
