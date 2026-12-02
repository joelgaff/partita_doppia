require "test_helper"

# The catalogue is what the Reports page, saved reports and page headings read: every entry has to hold up.
class Reports::CatalogTest < ActionDispatch::IntegrationTest
  test "every entry has an address, and a savable one a report class that says what it opens on" do
    Reports::Catalog::ENTRIES.each do |entry|
      assert respond_to?(entry.path_helper), "#{entry.key} has no route"
      next unless entry.savable?
      assert entry.report_class < Reports::BaseReport, entry.key
      assert_kind_of Hash, entry.report_class.defaults, entry.key
    end
  end

  test "keys and titles are each used once" do
    assert_equal Reports::Catalog::ENTRIES.size, Reports::Catalog::ENTRIES.map(&:key).uniq.size
    assert_equal Reports::Catalog::ENTRIES.size, Reports::Catalog::ENTRIES.map(&:title).uniq.size
  end

  test "every report controller is in the catalogue, under the name its pages go by" do
    Rails.application.eager_load!
    served = Reports::BaseController.descendants.select { |c| c.action_methods.include?("show") && c.subclasses.none? { |s| s.name.end_with?("RegistersController", "ActivitiesController") } }
    served.reject { |c| c.name.in?(%w[Reports::DocumentRegistersController Reports::ContactActivitiesController]) }.each do |controller|
      assert Reports::Catalog.for_controller(controller.controller_name), "#{controller.name} is not in Reports::Catalog"
    end
  end

  test "every listed entry opens for a signed-in person, on empty books too" do
    sign_in_as_launchpad_user(organizations(:one))
    Reports::Catalog.listed.each do |entry|
      get public_send(entry.path_helper)
      assert_response :success, entry.key
    end
  end
end
