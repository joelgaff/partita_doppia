class Api::V1::JournalEntriesController < Api::V1::DocumentsController
  self.documentable_class = JournalEntry

  private

  def preloads = [ :contact, { documentable: { lines: :tracking_selections } } ]
end
