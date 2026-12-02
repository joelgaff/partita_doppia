# Where a ledger entry came from, as a report names it: the kind of document
# that posted it, "Payment", or for a journal brought in from Xero the kind of
# transaction it was there.
module EntrySource
  extend ActiveSupport::Concern

  LABELS = { "JournalEntry" => "Manual journal" }.freeze

  def source_label = EntrySource.label_for(commercial_document)

  def self.label_for(record)
    case record
    when Payment  then "Payment"
    when Document
      imported = record.journal_entry? && Imports::XeroJournalsService::SOURCE_LABELS[record.documentable.xero_source_type]
      imported || LABELS[record.documentable_type] || record.documentable_type.underscore.humanize
    else "Journal"
    end
  end
end
