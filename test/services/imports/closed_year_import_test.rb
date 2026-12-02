require "test_helper"

# History for a closed year can arrive after the books have moved on. Bringing
# it in must leave everything dated after the lock date exactly as it was.
class Imports::ClosedYearImportTest < ActiveSupport::TestCase
  LOCK = Date.new(2026, 3, 31)

  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bundle = file_fixture("xero/bundle")

    # The chart and settings are here already; the closed year's documents are not.
    Dir.mktmpdir do |dir|
      FileUtils.cp([ @bundle.join("chart_of_accounts.csv"), @bundle.join("settings.yml") ], dir)
      assert_not Imports::BundleService.new(dir, organization: @org).call.failed?
    end

    @settings = @org.settings.reload
    @bank     = @settings.bank_account
    sales     = @org.plutus_accounts.find_by!(code: "200")
    hosting   = @org.plutus_accounts.find_by!(code: "400")

    # The year after: an invoice part paid, a bill, an expense.
    invoice = create_invoice(@org, client_name: "Acme Widgets", amount: 700, receivable: @settings.receivable_account, revenue: sales,
                             date: Date.new(2026, 5, 4), due_date: Date.new(2026, 6, 3), state: "approved")
    invoice.payments.create!(organization: @org, amount: 300, paid_on: Date.new(2026, 5, 20), bank_account: @bank)
    create_bill(@org, vendor: "Hetzner", amount: 130, category: hosting, payable: @settings.payable_account, date: Date.new(2026, 4, 5), state: "approved")
    create_expense(@org, vendor: "Registrar", amount: 25, category: hosting, bank_account: @bank, date: Date.new(2026, 4, 9))
    @settings.update!(lock_date: LOCK)
  end

  def rows(scope) = scope.order(:id).map { |r| r.attributes.except("updated_at") }

  # Everything dated after the lock date, and the settings, as plain data.
  def afterwards
    documents = @org.documents.where("date > ?", LOCK)
    entries   = Plutus::Entry.where("date > ?", LOCK)
    {
      documents:  rows(documents),
      types:      documents.order(:id).map { |d| d.documentable.attributes.except("updated_at") },
      lines:      documents.order(:id).flat_map { |d| rows(d.line_items) },
      payments:   rows(Payment.where("paid_on > ?", LOCK)),
      entries:    rows(entries),
      amounts:    rows(Plutus::Amount.where(entry_id: entries.select(:id))),
      settings:   @org.settings.reload.attributes.except("updated_at", "invoice_next_number")   # the counter: see its own test
    }
  end

  def assert_untouched(before, message)
    now = afterwards
    before.each_key { |key| assert_equal before[key], now[key], "#{message}: #{key} changed" }
  end

  test "a closed year arriving late changes nothing dated after it" do
    before = afterwards
    report = Imports::BundleService.new(@bundle, organization: @org).call

    assert_not report.failed?, report.to_s
    assert_equal 2, @org.documents.invoices.where("date <= ?", LOCK).count, "the closed year did come in, past the lock date"
    assert_untouched before, "first import"
  end

  test "the invoice counter only moves forward, past the numbers the closed year used" do
    was = @org.settings.invoice_next_number
    Imports::BundleService.new(@bundle, organization: @org).call

    assert_operator @org.settings.reload.invoice_next_number, :>=, was
    assert_not_includes Invoice.joins(:document).where(documents: { organization_id: @org.id }).pluck(:xero_invoice_number, :number).flatten,
                        @org.settings.next_invoice_number
  end

  test "running the same closed year again changes nothing dated after it" do
    Imports::BundleService.new(@bundle, organization: @org).call
    before = afterwards
    report = Imports::BundleService.new(@bundle, organization: @org).call

    assert_not report.failed?, report.to_s
    assert_untouched before, "second import"
  end

  test "a closed-year invoice paid later by hand is not paid twice by its import" do
    Imports::BundleService.new(@bundle, organization: @org).call
    inv2 = Invoice.joins(:document).where(documents: { organization_id: @org.id }).find_by!(xero_invoice_number: "INV-2").document
    Current.set(importing: true) { inv2.payments.each { |p| Ledger.reset_for(p); p.destroy! } }
    inv2.reload.payments.create!(organization: @org, amount: 500, paid_on: Date.new(2026, 4, 15), bank_account: @bank)
    before = afterwards

    Imports::BundleService.new(@bundle, organization: @org).call

    assert_untouched before, "import over a hand payment"
    assert_equal BigDecimal("500"), inv2.reload.payments.sum(:amount)
  end
end
