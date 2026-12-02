require "test_helper"
require "rake"

# reports:seed_saved makes saved reports from a YAML file kept outside the repo.
class ReportsTasksTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Organization.where.not(id: @org.id).destroy_all
    @klass = @org.tracking_categories.create!(name: "Class", options_attributes: [ { name: "North" }, { name: "South" } ])
    @north = @klass.options.find_by!(name: "North")
    @sales = Plutus::Revenue.create!(tenant: @org, name: "Sales", code: "200")
    @path  = file_fixture("reports/saved_reports.yml").to_s
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  teardown { ENV.delete("DRY_RUN") }

  test "it creates a saved report for each entry it can read" do
    out = run_task("reports:seed_saved", @path)
    assert_equal [ "Class not assigned", "Monthly P&L", "North by year", "Sales ledger" ], @org.saved_reports.order(:name).pluck(:name)

    monthly = @org.saved_reports.find_by!(name: "Monthly P&L")
    assert monthly.favorite
    assert_equal({ "preset" => "this_financial_year", "split" => "month", "total" => "1" }, monthly.options)
    assert_match(/created\s+Monthly P&L/, out)
    assert_match(/4 created, 0 updated, 2 skipped/, out)
  end

  test "tracking is named by category and option, an account by its code" do
    run_task("reports:seed_saved", @path)
    assert_equal [ @north.id.to_s ], @org.saved_reports.find_by!(name: "North by year").options["tracking_option_ids"]
    unassigned = @org.saved_reports.find_by!(name: "Class not assigned")
    assert_equal [ "none:#{@klass.id}" ], unassigned.options["tracking_option_ids"]
    assert_equal [ "Other income" ], unassigned.hidden_sections
    assert_equal @sales.id.to_s, @org.saved_reports.find_by!(name: "Sales ledger").options["account_id"]
  end

  test "what it can't place is skipped with the reason, and nothing half-made is left" do
    out = run_task("reports:seed_saved", @path)
    assert_match(/skipped\s+Unknown option: no option West in Class/, out)
    assert_match(/skipped\s+Unknown report: no report called horoscope/, out)
    assert_nil @org.saved_reports.find_by(name: "Unknown option")
  end

  test "running it again updates by name rather than making twins" do
    run_task("reports:seed_saved", @path)
    @org.saved_reports.find_by!(name: "Monthly P&L").update!(options: { "preset" => "last_month" }, favorite: false)
    out = run_task("reports:seed_saved", @path)
    assert_equal 4, @org.saved_reports.count
    assert_equal "this_financial_year", @org.saved_reports.find_by!(name: "Monthly P&L").options["preset"]
    assert_match(/0 created, 4 updated, 2 skipped/, out)
  end

  test "a dry run says what it would do and saves nothing" do
    ENV["DRY_RUN"] = "1"
    out = run_task("reports:seed_saved", @path)
    assert_equal 0, @org.saved_reports.count
    assert_match(/4 created, 0 updated, 2 skipped/, out)
    assert_match(/dry run/i, out)
  end

  test "it wants a file" do
    assert_raises(SystemExit) { capture_io { Rake::Task["reports:seed_saved"].tap(&:reenable).invoke } }
    assert_raises(SystemExit) { capture_io { Rake::Task["reports:seed_saved"].tap(&:reenable).invoke("/nowhere/at/all.yml") } }
  end

  private

  def run_task(name, *args)
    task = Rake::Task[name]
    task.reenable
    out, _err = capture_io { task.invoke(*args) }
    out
  end
end
