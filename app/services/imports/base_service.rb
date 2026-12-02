require "csv"

module Imports
  # Shared plumbing for all CSV importers.
  #
  # Subclasses implement #call and use the helpers below:
  #   - Result — value struct every importer returns
  #   - .csv(source, headers: true) — normalized CSV::Table
  #   - #parse_xero_date — ISO-8601 or Xero's `DD MMM YYYY`
  #
  # Header normalization strips a leading `*`, lowercases, and removes
  # whitespace so Xero's `*ContactName` and a hand-rolled `contact name`
  # both land as `contactname`.
  class BaseService
    Result = Struct.new(:created, :updated, :skipped, :errors, :duplicates, keyword_init: true) do
      def initialize(created: 0, updated: 0, skipped: 0, errors: [], duplicates: 0)
        super
      end
    end

    # Every importer's #call runs with Current.importing set, which lets it post
    # history to accounts archived since (see RefusesArchivedAccount). Prepended
    # as each subclass is defined, so no importer has to remember.
    #
    # Nothing an import touches gets a history line of its own (there would be
    # thousands); the run gets one, saying which importer, who and how much.
    module Importing
      def call(...)
        return super if Current.importing   # an import run by another import: the outer one answers for it
        Current.set(importing: true) { super }.tap { |result| log_import(result) }
      end

      private

      def log_import(result)
        organization = @organization || @budget&.organization
        counts = %i[created updated imported skipped].to_h { |key| [ key.to_s, result.try(key).to_i ] }.reject { |_, n| n.zero? }
        return if organization.nil? || counts.except("skipped").empty?
        AuditEvent.create!(organization: organization, user: (Current.user if Current.user&.organization_id == organization.id),
                           subject_type: "Import", subject_label: self.class.name.demodulize.delete_suffix("Service").underscore.humanize,
                           action: "imported", changed_fields: counts)
      end
    end

    def self.inherited(subclass)
      super
      subclass.prepend(Importing)
    end

    HEADER_CONVERTER = ->(h) { h.to_s.sub(/\A\*/, "").strip.downcase.gsub(/\s+/, "") }

    def self.csv(source)
      data = source.respond_to?(:read) ? source.read : source
      CSV.parse(data, headers: true, header_converters: HEADER_CONVERTER)
    end

    def self.parse_xero_date(value)
      return nil if value.blank?
      s = value.to_s.strip
      Date.parse(s)
    rescue ArgumentError
      begin
        Date.strptime(s, "%d %b %Y")
      rescue ArgumentError
        Date.strptime(s, "%d/%m/%Y")
      end
    end
  end
end
