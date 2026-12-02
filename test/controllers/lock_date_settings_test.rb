require "test_helper"

class LockDateSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Bank")
    @ar      = Plutus::Asset.create!(tenant: @org, name: "AR")
    @sales   = Plutus::Revenue.create!(tenant: @org, name: "Sales")
    @org.settings.update!(receivable_account: @ar)
    @old = create_invoice(@org, client_name: "Acme", amount: 500, receivable: @ar, revenue: @sales, date: Date.new(2026, 3, 10))
    @new = create_invoice(@org, client_name: "Acme", amount: 300, receivable: @ar, revenue: @sales, date: Date.new(2026, 4, 10))
    Current.reset
  end

  test "the lock date is set and cleared under Settings, Books" do
    get settings_path
    assert_select "form[action=?] input[type=date][name='organization_settings[lock_date]']", lock_date_settings_path

    patch lock_date_settings_path, params: { organization_settings: { lock_date: "2026-03-31" } }
    assert_redirected_to settings_path
    assert_equal Date.new(2026, 3, 31), @org.settings.reload.lock_date
    follow_redirect!
    assert_select ".flash", text: /locked up to Mar 31, 2026/

    patch lock_date_settings_path, params: { organization_settings: { lock_date: "" } }
    assert_nil @org.settings.reload.lock_date
    follow_redirect!
    assert_select ".flash", text: /no longer locked/
  end

  test "a locked document wears a lock and offers no edit; an open one is as before" do
    @org.settings.update!(lock_date: Date.new(2026, 3, 31))
    get invoice_path(@old)
    assert_select ".lock-mark", text: /Locked/
    assert_select "a[href=?]", edit_invoice_path(@old), count: 0
    get invoice_path(@new)
    assert_select ".lock-mark", count: 0
    assert_select "a[href=?]", edit_invoice_path(@new)
  end

  test "editing or voiding a locked document through the app is refused with the reason" do
    @org.settings.update!(lock_date: Date.new(2026, 3, 31))
    patch invoice_path(@old), params: { document: { reference: "changed" } }
    assert_response :unprocessable_entity
    assert_match(/locked up to Mar 31, 2026/, response.body)
    post void_invoice_path(@old)
    assert_not @old.reload.voided?
    post document_payments_path(@old), params: { payment: { amount: 50, paid_on: "2026-03-20", bank_account_id: @bank.id } }
    assert_equal 0, @old.payments.count
  end
end
