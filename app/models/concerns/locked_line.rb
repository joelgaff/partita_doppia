# A line of a document in the locked period can't be added, changed or
# removed (see LockDate). Included by LineItem and JournalLine, which say
# which document they belong to (`locking_document`).
module LockedLine
  extend ActiveSupport::Concern

  included do
    validate :document_not_locked, unless: -> { Current.importing }
    before_destroy :refuse_while_document_locked, unless: -> { Current.importing }
  end

  private

  def held_by_lock
    document = locking_document
    document if document&.persisted? && document.locked?(document.date_in_database)
  end

  def document_not_locked
    return unless new_record? || changed?
    document = held_by_lock and errors.add(:base, "#{document.label} #{document.locked_message}")
  end

  def refuse_while_document_locked
    document = held_by_lock or return
    errors.add(:base, "#{document.label} #{document.locked_message}")
    throw :abort
  end
end
