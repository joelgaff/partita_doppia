module Reports
  # Builds a catalogue report from its key and a request's parameters, for a
  # caller that has no page to pick things on (the API). A report about
  # something (an account, a category, a bank account, a contact) must be told
  # which; the pages default to the first one instead.
  class Builder
    class MissingSubject < StandardError; end
    class NoBudget < StandardError; end

    # The parameter naming what a report is about, and the keyword its class takes it as.
    SUBJECTS = {
      "account_summary"             => %i[account_id account],
      "profit_and_loss_by_tracking" => %i[tracking_category_id category],
      "tracking_summary"            => %i[tracking_category_id category],
      "bank_reconciliation"         => %i[bank_account_id bank_account],
      "contact_transactions"        => %i[contact_id contact]
    }.freeze

    # What a report shared by two catalogue entries is told to tell them apart.
    FIXED = {
      "invoice_register"  => { kind: :invoice },    "bill_register"     => { kind: :bill },
      "customer_activity" => { side: :receivable }, "supplier_activity" => { side: :payable }
    }.freeze

    # The settings a report's toolbar feature stands for, and the ones a few reports read besides.
    FEATURES = {
      compare: %w[compare_count compare_unit], split: %w[split], tracking: %w[tracking_option_ids], basis: %w[basis], budget: %w[budget_id],
      zero_rows: %w[zero_rows], show_codes: %w[show_codes], decimals: %w[decimals], percent_of_income: %w[percent_of_income],
      total: %w[total], ytd: %w[ytd], average: %w[average]
    }.freeze
    EXTRAS = {
      "accounts_receivable_aging" => %w[detail age_by days], "accounts_payable_aging" => %w[detail age_by days],
      "invoice_register" => %w[status detail contact_id], "bill_register" => %w[status detail contact_id],
      "customer_activity" => %w[contact_id], "supplier_activity" => %w[contact_id],
      "journal_report" => %w[source], "bank_reconciliation" => %w[detail statement_balance], "general_ledger" => %w[account_id contact_id]
    }.freeze

    attr_reader :entry, :options

    def initialize(key, organization:, params:)
      @entry        = Catalog[key]
      @organization = organization
      @params       = params
      raise ActiveRecord::RecordNotFound unless @entry&.savable?
      @options = Options.from_params(params, defaults: report_class.defaults, fiscal_year_end_month: organization.settings.financial_year_end_month)
    end

    def key          = entry.key
    def report_class = entry.report_class

    def self.requires(key) = SUBJECTS.dig(key, 0)&.to_s

    # Every setting a report reads, for a caller asking what it may send.
    def self.option_names(entry)
      dates = entry.report_class.as_of? ? %w[as_of] : %w[from to preset]
      dates + entry.report_class.offers.flat_map { |feature| FEATURES.fetch(feature, []) } + EXTRAS.fetch(entry.key, [])
    end

    def report
      @report ||= report_class.new(organization: @organization, options: report_options, **subject, **FIXED.fetch(key, {}), **extras).tap do |report|
        raise NoBudget if report_class.try(:budget_required?) && report.budget.nil?
      end
    end

    # The ids of what the report is about, as the caller sent them.
    def subject_params
      [ SUBJECTS.dig(key, 0), (:account_id if key == "general_ledger") ].compact.to_h { |name| [ name.to_s, @params[name].to_s ] }.compact_blank
    end

    private

    def report_options = key == "contact_transactions" ? options.merge(contact_id: nil) : options

    def subject
      return { accounts: [ (accounts.find(@params[:account_id]) unless @params[:account_id].in?([ nil, "", "all" ])) ].compact } if key == "general_ledger"
      param, keyword = SUBJECTS[key]
      return {} unless param
      raise MissingSubject, "#{param} is required for this report." if @params[param].blank?
      { keyword => scope_for(param).find(@params[param]) }
    end

    def extras = key == "bank_reconciliation" ? { statement_balance: @params[:statement_balance] } : {}

    def accounts = @organization.plutus_accounts

    def scope_for(param)
      { account_id: accounts, tracking_category_id: @organization.tracking_categories,
        bank_account_id: @organization.bank_accounts, contact_id: @organization.contacts }.fetch(param)
    end
  end
end
