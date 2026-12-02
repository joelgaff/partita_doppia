# A report kept under a name with the settings it was run with (Xero's "Save
# as"; listed under Reports → Custom). Running one opens its report with those
# settings; `layout` holds what the saved copy changes about the look.
class SavedReport < ApplicationRecord
  # The reports that can be saved: what each is called, the class that builds
  # it, and the preset it opens on (nil: a point-in-time report, today).
  TYPES = {
    "profit_and_loss"             => { title: "Profit and loss",             report: "Reports::ProfitAndLoss" },
    "profit_and_loss_by_tracking" => { title: "Profit and loss by tracking", report: "Reports::ProfitAndLossByTracking" },
    "tracking_summary"            => { title: "Tracking summary",            report: "Reports::TrackingSummary" },
    "balance_sheet"               => { title: "Balance sheet",               report: "Reports::BalanceSheet" },
    "trial_balance"               => { title: "Trial balance",               report: "Reports::TrialBalance" },
    "general_ledger"              => { title: "Account transactions",        report: "Reports::GeneralLedger" },
    "accounts_receivable_aging"   => { title: "Receivables aging",           report: "Reports::AccountsReceivableAging" },
    "accounts_payable_aging"      => { title: "Payables aging",              report: "Reports::AccountsPayableAging" },
    "general_ledger_summary"      => { title: "General ledger summary",      report: "Reports::GeneralLedgerSummary" },
    "account_summary"             => { title: "Account summary",             report: "Reports::AccountSummary" },
    "journal_report"              => { title: "Journal report",              report: "Reports::JournalReport" },
    "equity_summary"              => { title: "Owner's equity summary",      report: "Reports::EquitySummary" },
    "ledger_exceptions"           => { title: "General ledger exceptions",   report: "Reports::LedgerExceptions" },
    "invoice_register"            => { title: "Invoice register",            report: "Reports::DocumentRegister" },
    "bill_register"               => { title: "Bill register",               report: "Reports::DocumentRegister" },
    "customer_activity"           => { title: "Customer invoice activity",   report: "Reports::ContactActivity" },
    "supplier_activity"           => { title: "Supplier bill activity",      report: "Reports::ContactActivity" },
    "contact_transactions"        => { title: "Contact transactions",        report: "Reports::ContactTransactions" },
    "income_expense_by_contact"   => { title: "Income and expenses by contact", report: "Reports::IncomeExpenseByContact" },
    "billable_expenses_outstanding" => { title: "Billable expenses outstanding", report: "Reports::BillableExpensesOutstanding" },
    "cash_summary"                => { title: "Cash summary",                report: "Reports::CashSummary" },
    "cash_flow_statement"         => { title: "Cash flow statement",         report: "Reports::CashFlowStatement" },
    "bank_summary"                => { title: "Bank summary",                report: "Reports::BankSummary" },
    "bank_reconciliation"         => { title: "Bank reconciliation",         report: "Reports::BankReconciliation" },
    "duplicate_statement_lines"   => { title: "Duplicate statement lines",   report: "Reports::DuplicateStatementLines" },
    "budget_summary"              => { title: "Budget summary",              report: "Reports::BudgetSummary" },
    "budget_variance"             => { title: "Budget variance",             report: "Reports::BudgetVariance" }
  }.freeze

  # What a report page is about besides its options (an account, a category, a bank account, whether to list every line).
  SUBJECTS = %w[account_id tracking_category_id bank_account_id detail status age_by days].freeze

  belongs_to :organization

  normalizes :name, with: ->(name) { name.to_s.squish }
  validates :name, presence: true, length: { maximum: 80 }, uniqueness: { scope: :organization_id, case_sensitive: false }
  validates :report_type, inclusion: { in: TYPES.keys }

  before_validation :keep_only_what_the_report_reads

  scope :ordered,   -> { order(favorite: :desc).order(Arel.sql("lower(name)")) }
  scope :favorites, -> { where(favorite: true) }

  def kind         = TYPES.dig(report_type, :title)
  def report_class = TYPES.dig(report_type, :report)&.constantize
  def sections     = report_class&.sections || []

  # The settings as a report page's query, plus which saved report this is.
  def run_params = options.merge("saved" => id)

  def hidden_sections = Array(layout["hidden_sections"])

  def hidden_sections=(names)
    self.layout = layout.merge("hidden_sections" => Array(names).map(&:to_s) & sections)
  end

  # Options as a report would read them for this kind of report.
  def self.report_options(report_type, params, **context)
    defaults = TYPES.dig(report_type, :report)&.constantize&.defaults || {}
    Reports::Options.from_params(params, defaults: defaults, **context)
  end

  # Settings as they arrive from a query string or a form, reduced to what the
  # report reads, in its plain form: known settings, plus the ids of what the
  # page is about.
  def self.clean_options(report_type, given)
    given    = ActionController::Parameters.new(given.to_h) unless given.respond_to?(:permit)
    subjects = given.permit(*SUBJECTS).to_h.transform_values(&:to_s).select { |_, value| value.match?(/\A[a-z0-9_]{1,20}\z/) }   # an id or a short word; each page checks what it is given
    report_options(report_type, given).to_query.merge(subjects)
  end

  private

  def keep_only_what_the_report_reads
    return unless TYPES.key?(report_type)
    self.options = self.class.clean_options(report_type, options || {})
    self.layout  = { "hidden_sections" => hidden_sections & sections }
  end
end
