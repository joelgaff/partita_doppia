# The books are closed up to a date (Settings → Books): nothing dated on or
# before it can be created, changed, voided or removed, and nothing can be
# moved into or out of the closed period. Importers (Current.importing) are let
# through, as they are for archived accounts.
#
# Included by Document and Payment, which say which date they go by
# (`lock_dated_on`). A document's lines follow their document (LockedLine).
module LockDate
  extend ActiveSupport::Concern

  # Changes that are not the books': which customer a cost will be billed to.
  UNLOCKED_COLUMNS = %w[billable_to_id updated_at].freeze

  included do
    validate :not_in_locked_period, unless: -> { Current.importing }
    before_destroy :refuse_while_locked, prepend: true, unless: -> { Current.importing }
  end

  def lock_date = organization&.settings&.lock_date

  # Whether a date (its own, unless one is given) falls in the closed period.
  def locked?(on = lock_dated_on)
    closed = lock_date
    closed.present? && on.present? && on <= closed
  end

  def locked_message = "is in a period locked up to #{lock_date.strftime('%b %-d, %Y')}; change the lock date under Settings → Books first"

  # For the steps that skip validation (a void, an unwind): refuse loudly.
  def ensure_unlocked!
    return if Current.importing || !(locked? || locked?(lock_dated_on_was))
    errors.add(:base, locked_message)
    raise ActiveRecord::RecordInvalid.new(self)
  end

  private

  def not_in_locked_period
    return if persisted? && !changes_the_books?
    errors.add(:base, locked_message) if locked? || (persisted? && locked?(lock_dated_on_was))
  end

  # Whether this save changes anything the lock protects. A record made of
  # more than its own row (a document and its type record) says so itself.
  def changes_the_books? = (changes.keys - UNLOCKED_COLUMNS).any?

  def refuse_while_locked
    return unless locked?(lock_dated_on_was || lock_dated_on)
    errors.add(:base, locked_message)
    throw :abort
  end
end
