require "application_system_test_case"

# One pick under the lines sets a tracking category on every line of the form.
class TrackingForAllLinesTest < ApplicationSystemTestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @ar    = Plutus::Asset.create!(tenant: @org, name: "AR", code: "1200")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Timing Services", code: "4700")
    @org.settings.update!(receivable_account: @ar)
    @klass  = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @region = @org.tracking_categories.create!(name: "Region", options_attributes: [ { name: "East" } ])
    @north, @south = @klass.options.order(:id).to_a
    @east = @region.options.sole
    @invoice = @org.documents.create!(date: Date.new(2026, 3, 5), documentable: Invoice.new(client_name: "Acme", due_date: Date.new(2026, 3, 20), receivable_account: @ar),
      line_items_attributes: [ { description: "Timing", quantity: 1, unit_amount: 100, account_id: @sales.id, tracking_option_ids: [ @south.id ] },
                               { description: "Travel", quantity: 1, unit_amount: 50, account_id: @sales.id } ])
    sign_in_as_launchpad_user(@org)
  end

  def chosen(category) = all("tbody[data-line-items-target=rows] select[data-tracking-category='#{category.id}']").map(&:value)

  def every_line(category) = find("select[aria-label='#{category} on every line']")

  test "each category has its own pick, which sets every line, added ones included, and can clear them" do
    visit edit_invoice_path(@invoice)
    click_on "+ Add line"
    assert_equal [ @south.id.to_s, "", "" ], chosen(@klass)

    every_line("Class").select("North")
    assert_equal [ @north.id.to_s ] * 3, chosen(@klass)
    assert_selector "[data-line-items-target=said]", text: "Class set to North on 3 lines"
    assert_equal [ "" ] * 3, chosen(@region), "the other category is left alone"
    every_line("Region").select("East")
    assert_equal [ @east.id.to_s ] * 3, chosen(@region)

    all("tbody[data-line-items-target=rows] tr").last.find("button[data-action*='line-items#remove']").click
    click_on "Update invoice"
    assert_text "Timing"
    assert_equal [ [ @north.id, @east.id ] ] * 2, @invoice.reload.line_items.map { |l| l.tracking_option_ids.sort }

    visit edit_invoice_path(@invoice)
    every_line("Class").select("None")
    assert_equal [ "" ] * 2, chosen(@klass)
    assert_selector "[data-line-items-target=said]", text: "Class cleared on 2 lines"
  end

  test "on a phone, where a line's tracking is folded away, a pick opens the lines to show what it set" do
    on_phone
    visit edit_invoice_path(@invoice)
    assert_no_selector "tbody[data-line-items-target=rows] select[data-tracking-category='#{@klass.id}']", visible: true
    every_line("Class").select("North")
    assert_selector "tbody[data-line-items-target=rows] select[data-tracking-category='#{@klass.id}']", visible: true, count: 2
    assert_selector "[data-line-items-target=said]", text: "Class set to North on 2 lines"
    assert_fits_viewport("invoice form after a pick for every line")
  end
end
