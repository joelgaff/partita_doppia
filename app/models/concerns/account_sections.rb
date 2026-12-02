# Where an income or expense account sits on the profit and loss. The section
# comes from the type Xero gave the account (`xero_type`, kept by the chart
# import in either of Xero's spellings); an account made by hand, or one whose
# type says nothing useful, follows its own ledger type.
module AccountSections
  extend ActiveSupport::Concern

  # In statement order, with the heading each prints under.
  SECTIONS = {
    income:            "Income",
    cost_of_sales:     "Cost of goods sold",
    operating_expense: "Operating expenses",
    other_income:      "Other income",
    other_expense:     "Other expenses"
  }.freeze

  # Xero's type names, squeezed (see ChartOfAccountsImportService::SQUEEZE).
  # "OTHER EXPENSE" is ours: Xero has no such type, a hand-made account can.
  XERO_TYPES = {
    "REVENUE" => :income, "SALES" => :income,
    "OTHERINCOME" => :other_income,
    "DIRECTCOSTS" => :cost_of_sales,
    "EXPENSE" => :operating_expense, "OVERHEADS" => :operating_expense, "OVERHEAD" => :operating_expense,
    "DEPRECIATN" => :operating_expense, "DEPRECIATION" => :operating_expense,
    "WAGESEXPENSE" => :operating_expense, "SUPERANNUATIONEXPENSE" => :operating_expense, "ROUNDING" => :operating_expense,
    "OTHEREXPENSE" => :other_expense
  }.freeze

  # The sections each side of the statement has, the first being where an
  # account with no telling type goes; and the type written to put one there.
  SIDES = { "Plutus::Revenue" => %i[income other_income], "Plutus::Expense" => %i[operating_expense cost_of_sales other_expense] }.freeze
  TYPE_FOR = { income: "REVENUE", other_income: "OTHER INCOME", cost_of_sales: "DIRECT COSTS",
               operating_expense: "EXPENSE", other_expense: "OTHER EXPENSE" }.freeze

  def report_section
    side = SIDES[type] or return nil
    section = XERO_TYPES[xero_type.to_s.upcase.gsub(/[^A-Z0-9]/, "")]
    side.include?(section) ? section : side.first
  end

  # The type to write for a section chosen on the form: nil when it is not one
  # of this account's, and the type it already has when that already says so
  # (an imported "OVERHEADS" is not flattened to "EXPENSE").
  def xero_type_for_section(chosen)
    section = report_section_choices.key(chosen) && XERO_TYPES[chosen.to_s.upcase.gsub(/[^A-Z0-9]/, "")] or return nil
    section == report_section && xero_type.present? ? xero_type : chosen
  end

  # The form value standing for the section it is in now.
  def report_section_type = TYPE_FOR[report_section]

  # { heading => xero_type } for the account form, in statement order.
  def report_section_choices
    side = SIDES[type] or return {}
    SECTIONS.slice(*side).to_h { |section, name| [ name, TYPE_FOR.fetch(section) ] }
  end
end
