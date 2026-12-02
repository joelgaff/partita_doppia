require "test_helper"

class StatementMailerTest < ActionMailer::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank = create_bank_account(@org, name: "Bank")
    ar    = Plutus::Asset.create!(tenant: @org, name: "AR")
    sales = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @acme = @org.contacts.create!(name: "Acme", kind: "customer", email: "ap@acme.example")
    @old  = create_invoice(@org, contact: @acme, amount: 300, receivable: ar, revenue: sales, date: Date.new(2026, 2, 10), due_date: Date.new(2026, 3, 12))
    @new  = create_invoice(@org, contact: @acme, amount: 1000, receivable: ar, revenue: sales, date: Date.new(2026, 3, 5), due_date: Date.new(2026, 4, 4))
    @new.payments.create!(organization: @org, amount: 400, paid_on: Date.new(2026, 3, 20), bank_account: @bank)
    other = @org.contacts.create!(name: "Birch", kind: "customer")
    create_invoice(@org, contact: other, amount: 77, receivable: ar, revenue: sales, date: Date.new(2026, 3, 6))
  end

  def statement(kind = "activity") = Statement.new(organization: @org, contact: @acme, from: Date.new(2026, 3, 1), to: Date.new(2026, 3, 31), kind: kind)

  test "an activity statement opens with what was owed, lists the period and closes on what is owed now" do
    s = statement
    assert_equal BigDecimal("300"), s.opening
    assert_equal [ [ Date.new(2026, 3, 5), @new.label, 1000, 1300 ], [ Date.new(2026, 3, 20), "Payment · #{@new.label}", -400, 900 ] ],
                 s.lines.map { |l| [ l.date, l.label, l.amount.to_i, l.balance.to_i ] }
    assert_equal BigDecimal("900"), s.balance
    assert_equal "Statement for Acme, Mar 2026", s.title
  end

  test "an outstanding statement lists only what is still unpaid at the date" do
    s = statement("outstanding")
    assert_nil s.opening
    assert_equal [ [ @old.label, 300, 300 ], [ @new.label, 600, 900 ] ], s.lines.map { |l| [ l.label, l.amount.to_i, l.balance.to_i ] }
    assert_equal BigDecimal("900"), s.balance
  end

  test "the statement goes to the customer with its PDF attached" do
    mail = StatementMailer.send_statement(@acme, to: @acme.email, period_from: Date.new(2026, 3, 1), period_to: Date.new(2026, 3, 31))
    assert_equal [ "ap@acme.example" ], mail.to
    assert_match(/Statement from #{Regexp.escape(@org.name)}/, mail.subject)
    assert_match(/900\.00/, mail.body.encoded)
    pdf = mail.attachments["statement-acme-2026-03-31.pdf"]
    assert pdf, "PDF attached"
    assert_equal "application/pdf", pdf.mime_type
    assert pdf.body.decoded.start_with?("%PDF-")
  end
end
