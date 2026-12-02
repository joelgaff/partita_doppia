require "test_helper"

class AuditEventTest < ActiveSupport::TestCase
  setup do
    @org  = organizations(:one)
    @user = @org.users.create!(email_address: "ana@example.test", name: "Ana")
    Current.organization = @org
    Current.user = @user
    @bank  = create_bank_account(@org, name: "Bank")
    @ar    = Plutus::Asset.create!(tenant: @org, name: "AR")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    AuditEvent.delete_all
  end

  def last_event = AuditEvent.order(:id).last

  test "creating a record is logged with who did it and what it is" do
    contact = @org.contacts.create!(name: "Acme", kind: "customer")
    event = last_event
    assert_equal [ @org, @user, contact, "created", "Acme" ], [ event.organization, event.user, event.subject, event.action, event.subject_label ]
    assert_equal "Contact", event.subject_type
  end

  test "an edit records the fields that changed, from and to, and leaves the noise out" do
    contact = @org.contacts.create!(name: "Acme", kind: "customer", email: "a@acme.example")
    contact.update!(email: "b@acme.example", phone: "555")
    event = last_event
    assert_equal "updated", event.action
    assert_equal({ "email" => [ "a@acme.example", "b@acme.example" ], "phone" => [ nil, "555" ] }, event.changed_fields)
    assert_no_difference -> { AuditEvent.count } do
      contact.touch
      contact.update!(email: "b@acme.example")
    end
  end

  test "a secret field is recorded as changed, never its value" do
    contact = @org.contacts.create!(name: "Acme", kind: "customer", tax_number: "12-3456789")
    assert_equal "changed", last_event.changed_fields["tax_number"]
    contact.update!(tax_number: "98-7654321")
    assert_equal({ "tax_number" => "changed" }, last_event.changed_fields)
    assert_no_match(/3456789|7654321/, AuditEvent.pluck(:changed_fields).to_json)
  end

  test "removing a record keeps its name in the log" do
    contact = @org.contacts.create!(name: "Gone Ltd", kind: "customer")
    contact.destroy!
    assert_equal [ "destroyed", "Gone Ltd", nil ], [ last_event.action, last_event.subject_label, last_event.subject ]
  end

  test "documents, payments, accounts, bank accounts, settings and people are all logged" do
    invoice = create_invoice(@org, client_name: "Acme", amount: 500, receivable: @ar, revenue: @sales)
    assert_equal [ "Document", "created", invoice.label ], [ last_event.subject_type, last_event.action, last_event.subject_label ]
    payment = invoice.payments.create!(organization: @org, amount: 100, paid_on: Date.current, bank_account: @bank)
    assert_equal [ "Payment", "created" ], [ last_event.subject_type, last_event.action ]
    invoice.update_and_repost!(reference: "PO-1")
    assert_equal({ "reference" => [ nil, "PO-1" ] }, last_event.changed_fields)
    assert last_event.settled, "it had a payment when it was edited"
    payment.unwind!
    assert_equal [ "Payment", "destroyed" ], [ last_event.subject_type, last_event.action ]

    @sales.archive!
    assert_equal [ "Plutus::Account", "updated", "Sales" ], [ last_event.subject_type, last_event.action, last_event.subject_label ]
    assert last_event.changed_fields.key?("archived_at")
    @bank.update!(last_four: "4321")
    assert_equal [ "BankAccount", { "last_four" => [ nil, "4321" ] } ], [ last_event.subject_type, last_event.changed_fields ]
    @org.settings.update!(lock_date: Date.new(2026, 3, 31))
    assert_equal [ "OrganizationSettings", { "lock_date" => [ nil, "2026-03-31" ] } ], [ last_event.subject_type, last_event.changed_fields ]
    @org.users.create!(email_address: "new@example.test")
    assert_equal [ "User", "created", "new@example.test" ], [ last_event.subject_type, last_event.action, last_event.subject_label ]
  end

  test "a change to what only the kind of document holds is on the document's line" do
    savings = create_bank_account(@org, name: "Savings", kind: "savings")
    hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting")
    spend   = create_expense(@org, vendor: "Hostco", amount: 40, category: hosting, bank_account: @bank)
    spend.update_and_repost!(documentable_attributes: { bank_account_id: savings.id })
    assert_equal [ "Document", "updated", { "bank_account_id" => [ @bank.id, savings.id ] } ], [ last_event.subject_type, last_event.action, last_event.changed_fields ]
  end

  test "sign-in codes and the like are not edits, and an import logs nothing" do
    assert_no_difference -> { AuditEvent.count } do
      @user.update!(login_code_attempts: 2, theme: "light")
      Current.set(importing: true) { @org.contacts.create!(name: "Imported", kind: "customer") }
    end
  end

  test "an import writes one line for the run: which importer, who ran it and how much it brought in" do
    Plutus::Expense.create!(tenant: @org, name: "Rent", code: "400")
    Plutus::Liability.create!(tenant: @org, name: "Accruals", code: "2100")
    csv = "JournalDate,JournalNumber,SourceType,Description,AccountCode,NetAmount\n2026-01-31,MJ-a,MANJOURNAL,Accrue rent,400,100\n2026-01-31,MJ-a,MANJOURNAL,Accrue rent,2100,-100\n"
    assert_difference -> { AuditEvent.count }, 1 do
      Imports::XeroJournalsService.new(csv, organization: @org).call
    end
    event = last_event
    assert_equal [ "Import", "imported", "Xero journals", @user ], [ event.subject_type, event.action, event.subject_label, event.user ]
    assert_equal 1, event.changed_fields["created"]
    assert_equal "1 created", event.summary
    assert_equal "Imports", event.kind

    assert_no_difference -> { AuditEvent.count } do
      Imports::XeroJournalsService.new("JournalDate,JournalNumber,AccountCode,NetAmount\n", organization: @org).call   # nothing in it: nothing to say
    end
  end

  test "who did it is kept on the line, so removing or renaming the person later doesn't rewrite history" do
    @org.contacts.create!(name: "Acme", kind: "customer")
    event = last_event
    assert_equal "Ana (ana@example.test)", event.actor
    @user.update!(name: "Somebody Else")
    assert_equal "Ana (ana@example.test)", event.reload.actor
    Current.set(importing: true) { @user.destroy! }
    assert_equal "Ana (ana@example.test)", AuditEvent.find(event.id).actor
  end

  test "an event belongs to its organisation and is never changed afterwards" do
    @org.contacts.create!(name: "Acme", kind: "customer")
    event = last_event
    assert_raises(ActiveRecord::ReadOnlyRecord) { event.update!(action: "nothing") }
    assert_empty Organization.create!(name: "Elsewhere").audit_events
  end
end
