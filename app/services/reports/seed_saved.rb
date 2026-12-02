module Reports
  # Makes saved reports from a list of plain entries (the YAML that
  # reports:seed_saved reads), so an installation's own set of custom reports
  # can live outside this repository. Tracking is named by category and option
  # and an account by its code, since ids differ from one database to the next.
  #
  #   - name: Monthly P&L            # required; an entry with a name already in use updates that report
  #     report: profit_and_loss     # required; a key of SavedReport::TYPES
  #     favorite: true
  #     options: { preset: this_financial_year, split: month }   # anything Reports::Options reads
  #     tracking: { Class: North }  # or `Class: none` for lines with no option of it
  #     account: "200"              # the general ledger's account, by code or name
  #     hide: [ Other income ]      # sections left out
  class SeedSaved
    Result = Struct.new(:outcome, :name, :reason, keyword_init: true)   # outcome: :created, :updated or :skipped
    Unplaceable = Class.new(StandardError)

    def initialize(organization, entries)
      @organization, @entries = organization, Array(entries)
    end

    def call = @entries.map { |entry| seed(entry.to_h.deep_stringify_keys) }

    private

    def seed(entry)
      name, type = entry["name"].to_s.squish, entry["report"].to_s
      raise Unplaceable, "no report called #{type.presence || '(blank)'}" unless SavedReport::TYPES.key?(type)

      report = @organization.saved_reports.where("lower(name) = ?", name.downcase).first_or_initialize
      outcome = report.new_record? ? :created : :updated
      report.assign_attributes(name: name, report_type: type, favorite: entry["favorite"] ? true : false, options: options_for(entry))
      report.hidden_sections = Array(entry["hide"])
      raise Unplaceable, report.errors.full_messages.to_sentence unless report.save
      Result.new(outcome: outcome, name: name)
    rescue Unplaceable => e
      Result.new(outcome: :skipped, name: entry["name"].to_s, reason: e.message)
    end

    def options_for(entry)
      options = (entry["options"] || {}).to_h.transform_values { |v| v.in?([ true, false ]) ? (v ? "1" : "0") : v.to_s }
      tracking = (entry["tracking"] || {}).map { |category, option| tracking_filter(category.to_s, option.to_s) }
      options["tracking_option_ids"] = tracking if tracking.any?
      options["account_id"] = account(entry["account"].to_s).id.to_s if entry["account"].present?
      options
    end

    def tracking_filter(category_name, option_name)
      category = @organization.tracking_categories.find_by("lower(name) = ?", category_name.downcase) or raise Unplaceable, "no tracking category #{category_name}"
      return "none:#{category.id}" if option_name.casecmp?("none")
      option = category.options.find_by("lower(name) = ?", option_name.downcase) or raise Unplaceable, "no option #{option_name} in #{category.name}"
      option.id.to_s
    end

    def account(code_or_name)
      scope = @organization.plutus_accounts
      scope.find_by(code: code_or_name) || scope.find_by("lower(name) = ?", code_or_name.downcase) or raise Unplaceable, "no account #{code_or_name}"
    end
  end
end
