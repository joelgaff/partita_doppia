# A plan for the profit and loss: a figure for each account and month (Xero's
# Budget Manager). An organisation may keep several; one may be for a single
# tracking option, a budget for one event.
class Budget < ApplicationRecord
  include Auditable
  audited organization: ->(b) { b.organization }, label: ->(b) { b.name }, only: %w[name tracking_option_id]

  belongs_to :organization
  belongs_to :tracking_option, optional: true
  has_many :lines, class_name: "BudgetLine", dependent: :delete_all, inverse_of: :budget

  normalizes :name, with: ->(name) { name.to_s.squish }
  validates :name, presence: true, length: { maximum: 80 }, uniqueness: { scope: :organization_id, case_sensitive: false }
  validate  :tracking_option_is_ours

  scope :ordered, -> { order(Arel.sql("lower(name)")) }

  # { account_id => amount } budgeted over a period, zero when absent. A month
  # counts whole, when the period reaches its first day; figures read the way
  # the profit and loss shows them (income and expenses both positive).
  def balances(period)
    scope = lines
    scope = scope.where(month: period.from..) if period.from
    scope = scope.where(month: ..period.to)   if period.to
    Hash.new(BigDecimal("0")).merge(scope.group(:account_id).sum(:amount))
  end

  # The first and last month holding a figure, or nil when it is empty.
  def months = lines.minimum(:month)&.then { |first| first..lines.maximum(:month) }

  private

  def tracking_option_is_ours
    return if tracking_option.nil? || tracking_option.tracking_category.organization_id == organization_id
    errors.add(:tracking_option, "must belong to this organization")
  end
end
