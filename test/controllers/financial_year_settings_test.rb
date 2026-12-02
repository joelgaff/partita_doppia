require "test_helper"

# The month the financial year ends in: Settings → Books. Report presets
# ("This financial year", "Year to date") follow it.
class FinancialYearSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @org = organizations(:one)
    sign_in_as_launchpad_user(@org)
  end

  test "the financial year ends in December until told otherwise" do
    assert_equal 12, @org.settings.financial_year_end_month
    assert_equal Date.new(2026, 1, 1), @org.settings.financial_year_start(Date.new(2026, 5, 14))
  end

  test "the Books panel shows the month and saves another" do
    get settings_path
    assert_select "select[name='organization_settings[financial_year_end_month]'] option[selected][value='12']", text: "December"

    patch financial_year_settings_path, params: { organization_settings: { financial_year_end_month: "6" } }
    assert_redirected_to settings_path
    assert_match(/1 July/, flash[:notice])
    assert_equal 6, @org.settings.reload.financial_year_end_month
    assert_equal Date.new(2025, 7, 1), @org.settings.financial_year_start(Date.new(2026, 5, 14))
  end

  test "a month that isn't one is refused" do
    patch financial_year_settings_path, params: { organization_settings: { financial_year_end_month: "13" } }
    assert_redirected_to settings_path
    assert_match(/not saved/i, flash[:alert])
    assert_equal 12, @org.reload.settings.financial_year_end_month
  end
end
