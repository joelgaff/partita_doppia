module Reports
  # Every report page there is, once: what it is called, the class that builds
  # it, and the line that describes it on the Reports page. The Reports index,
  # the saved-report types, each page's heading and its address
  # (`reports_<key>_path`) all read from here, so a new report is one entry, a
  # route and its class.
  #
  # `report` is nil for a page under Reports that is not a report table (the
  # budget manager, the cash projection): it is listed but can't be saved.
  # `blurb` is nil for a report reached from somewhere else (the ledger, from
  # the sidebar), which the index leaves out.
  module Catalog
    Entry = Struct.new(:key, :title, :report, :blurb, keyword_init: true) do
      def report_class = report&.constantize
      def savable?     = report.present?
      def listed?      = blurb.present?
      def path_helper  = "reports_#{key}_path"
    end

    ENTRIES = [
      [ "profit_and_loss",             "Profit and loss",                "Reports::ProfitAndLoss",               "Income less expenses over a date range, on accrual or cash basis." ],
      [ "profit_and_loss_by_tracking", "Profit and loss by tracking",    "Reports::ProfitAndLossByTracking",     "The profit and loss with a column for each option of a tracking category." ],
      [ "tracking_summary",            "Tracking summary",               "Reports::TrackingSummary",             "Income, expenses and net for each option of a tracking category." ],
      [ "balance_sheet",               "Balance sheet",                  "Reports::BalanceSheet",                "Assets = Liabilities + Equity as of a date." ],
      [ "trial_balance",               "Trial balance",                  "Reports::TrialBalance",                "Every account's debit or credit position. Sanity check." ],
      [ "general_ledger",              "Account transactions",           "Reports::GeneralLedger",               nil ],
      [ "accounts_receivable_aging",   "Receivables aging",              "Reports::AccountsReceivableAging",     "Outstanding invoices bucketed by days past due." ],
      [ "accounts_payable_aging",      "Payables aging",                 "Reports::AccountsPayableAging",        "Outstanding bills bucketed by days past due." ],
      [ "general_ledger_summary",      "General ledger summary",         "Reports::GeneralLedgerSummary",        "Each account's opening balance, debits, credits and closing balance." ],
      [ "account_summary",             "Account summary",                "Reports::AccountSummary",              "One account month by month." ],
      [ "journal_report",              "Journal report",                 "Reports::JournalReport",               "Every ledger entry with what it debited and credited." ],
      [ "equity_summary",              "Owner's equity summary",         "Reports::EquitySummary",               "Equity accounts and earnings: opening, movement, closing." ],
      [ "ledger_exceptions",           "General ledger exceptions",      "Reports::LedgerExceptions",            "Lines that look unlike the rest of their account. A review aid." ],
      [ "invoice_register",            "Invoice register",               "Reports::DocumentRegister",            "Invoices in a period with status, total, paid and outstanding; or line by line." ],
      [ "bill_register",               "Bill register",                  "Reports::DocumentRegister",            "Bills in a period, the same way." ],
      [ "customer_activity",           "Customer invoice activity",      "Reports::ContactActivity",             "Per customer: opening balance, invoices, payments, closing balance. Statements start here." ],
      [ "supplier_activity",           "Supplier bill activity",         "Reports::ContactActivity",             "Per vendor: opening balance, bills, payments, closing balance." ],
      [ "contact_transactions",        "Contact transactions",           "Reports::ContactTransactions",         "Everything with one contact in a period." ],
      [ "income_expense_by_contact",   "Income and expenses by contact", "Reports::IncomeExpenseByContact",      "Income, expenses and the net for each contact." ],
      [ "billable_expenses_outstanding", "Billable expenses outstanding", "Reports::BillableExpensesOutstanding", "Costs flagged for a customer and not yet invoiced." ],
      [ "cash_summary",                "Cash summary",                   "Reports::CashSummary",                 "How cash moved, by the account each movement was for." ],
      [ "cash_flow_statement",         "Cash flow statement",            "Reports::CashFlowStatement",           "Cash from operating, investing and financing." ],
      [ "cash_projection",             "Cash projection",                nil,                                    "The bank balance over the next 7, 30 or 60 days from what is owed and owing." ],
      [ "bank_summary",                "Bank summary",                   "Reports::BankSummary",                 "Each bank account and card: opening, received, spent, closing." ],
      [ "bank_reconciliation",         "Bank reconciliation",            "Reports::BankReconciliation",          "One account's books beside its statement as at a date, with what is outstanding." ],
      [ "duplicate_statement_lines",   "Duplicate statement lines",      "Reports::DuplicateStatementLines",     "Statement lines that look imported twice." ],
      [ "budgets",                     "Budgets",                        nil,                                    "A figure for each account and month: enter them, import them from Xero, export them." ],
      [ "budget_summary",              "Budget summary",                 "Reports::BudgetSummary",               "A budget laid out as a profit and loss, month by month." ],
      [ "budget_variance",             "Budget variance",                "Reports::BudgetVariance",              "Actual against budget for a period, and for the year so far." ]
    ].map { |key, title, report, blurb| Entry.new(key: key, title: title, report: report, blurb: blurb) }.freeze

    BY_KEY = ENTRIES.index_by(&:key).freeze

    def self.[](key) = BY_KEY[key.to_s]
    def self.listed  = ENTRIES.select(&:listed?)
    def self.savable = ENTRIES.select(&:savable?)

    # The entry a controller serves: named for it, in the singular or as it stands.
    def self.for_controller(name) = BY_KEY[name.to_s] || BY_KEY[name.to_s.singularize]
  end
end
