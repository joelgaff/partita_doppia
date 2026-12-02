# One cell of a budget: what an account is expected to come to in a month.
class BudgetLine < ApplicationRecord
  belongs_to :budget, inverse_of: :lines
  belongs_to :account, class_name: "Plutus::Account"

  before_validation { self.month = month&.beginning_of_month }
  validates :month, presence: true, uniqueness: { scope: %i[budget_id account_id] }
  validates :amount, numericality: true
  scoped_to_organization :account, organization: ->(line) { line.budget&.organization }
end
