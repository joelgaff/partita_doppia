# Saved reports from a file. ORG_ID=n picks the organisation, otherwise the
# single one. DRY_RUN=1 rolls the work back.
#
#   bin/rails 'reports:seed_saved[/path/to/saved_reports.yml]'
#
# The file is a YAML list (see Reports::SeedSaved for the keys). It names an
# installation's own reports, so it belongs outside this repository.
namespace :reports do
  desc "Create or update saved reports from a YAML file: reports:seed_saved[/path/to/file.yml]"
  task :seed_saved, [ :path ] => :environment do |_, args|
    path = args[:path].to_s
    abort "usage: bin/rails 'reports:seed_saved[/path/to/saved_reports.yml]'" if path.blank?
    abort "no file at #{path}" unless File.file?(path)

    org     = ENV["ORG_ID"].present? ? Organization.find(ENV["ORG_ID"]) : Organization.sole
    entries = YAML.safe_load_file(path) || []
    dry_run = ENV["DRY_RUN"].present?

    results = nil
    ActiveRecord::Base.transaction do
      results = Reports::SeedSaved.new(org, entries).call
      raise ActiveRecord::Rollback if dry_run
    end

    results.each { |r| puts [ r.outcome.to_s.ljust(8), r.name, (": #{r.reason}" if r.reason) ].compact.join(" ").sub(" :", ":") }
    counts = results.map(&:outcome).tally
    puts "#{counts.fetch(:created, 0)} created, #{counts.fetch(:updated, 0)} updated, #{counts.fetch(:skipped, 0)} skipped in #{org.name}#{' (dry run, nothing saved)' if dry_run}"
  end
end
