class Api::V1::JournalEntriesController < Api::V1::DocumentsController
  self.documentable_class = JournalEntry
  self.type_fields = %i[narrative cash_basis]
  self.line_fields = [ :id, :account_id, :debit, :credit, :memo, { tracking_option_ids: [] } ].freeze

  private

  def preloads = [ :contact, { documentable: { lines: :tracking_selections } } ]

  # A journal's lines live on the journal entry, as debit and credit amounts.
  def lines_attributes(lines)
    lines = lines.map { |line| line.to_h.transform_keys { |key| { "debit" => "debit_amount", "credit" => "credit_amount" }.fetch(key, key) } }
    { documentable_attributes: { lines_attributes: replacing(@document.journal_entry.lines, lines) } }
  end
end
