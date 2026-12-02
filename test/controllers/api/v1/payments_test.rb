require "test_helper"

class Api::V1::PaymentsTest < ApiTestCase
  setup do
    @bank  = create_bank_account(@org, name: "Checking", code: "090")
    @card  = create_bank_account(@org, name: "Card", code: "091", kind: "credit_card")
    @ar    = Plutus::Asset.create!(tenant: @org, name: "AR")
    @ap    = Plutus::Liability.create!(tenant: @org, name: "AP")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @rent  = Plutus::Expense.create!(tenant: @org, name: "Rent")
    @invoice = create_invoice(@org, client_name: "Acme", amount: 500, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 1), state: "approved")
    @bill    = create_bill(@org, vendor: "Hostco", amount: 80, category: @rent, payable: @ap, date: Date.new(2026, 3, 2), state: "approved")
    @first  = @invoice.payments.create!(organization: @org, amount: 200, paid_on: Date.new(2026, 3, 10), bank_account: @bank, reference: "ACH 1", memo: "Half")
    @second = @invoice.payments.create!(organization: @org, amount: 300, paid_on: Date.new(2026, 4, 10), bank_account: @bank)
    @paid   = @bill.payments.create!(organization: @org, amount: 80, paid_on: Date.new(2026, 4, 12), bank_account: @card)
  end

  def ids = json.map { |p| p["id"] }

  test "index: newest first, each saying what it paid" do
    api_get "/payments"

    assert_equal [ @paid.id, @second.id, @first.id ], ids
    assert_equal({ "id" => @first.id, "document_id" => @invoice.id, "document_type" => "invoice", "direction" => "received", "amount" => "200.00",
                   "paid_on" => "2026-03-10", "bank_account_id" => @bank.id, "bank_transaction_id" => nil, "reference" => "ACH 1", "memo" => "Half" },
                 json.last.except("created_at", "updated_at"))
    assert_equal [ "bill", "made" ], json.first.values_at("document_type", "direction")
  end

  test "index narrows by document, bank account and dates" do
    api_get "/payments", document_id: @invoice.id
    assert_equal [ @second.id, @first.id ], ids
    api_get "/payments", bank_account_id: @card.id
    assert_equal [ @paid.id ], ids
    api_get "/payments", from: "2026-04-01", to: "2026-04-10"
    assert_equal [ @second.id ], ids
  end

  test "show" do
    api_get "/payments/#{@paid.id}"
    assert_equal "80.00", json["amount"]
    api_get "/payments/0"
    assert_response :not_found
  end
end
