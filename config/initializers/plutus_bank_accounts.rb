# A ledger account may be the face of one bank account (see BankAccount), and
# can be archived (see AccountArchiving) searched (see Searchable), paired with
# the income account its costs are billed as (see BillingIncome), and placed in a
# section of the profit and loss (see AccountSections). A ledger entry says
# where it came from (see EntrySource).
Rails.application.config.to_prepare do
  Plutus::Account.include AccountArchiving unless Plutus::Account.include?(AccountArchiving)
  unless Plutus::Account.include?(Searchable)
    Plutus::Account.include Searchable
    Plutus::Account.searchable_by :name, :code, :description
  end
  Plutus::Account.include BillingIncome unless Plutus::Account.include?(BillingIncome)
  Plutus::Account.include AccountSections unless Plutus::Account.include?(AccountSections)
  Plutus::Account.include AccountLabels unless Plutus::Account.include?(AccountLabels)
  unless Plutus::Account.include?(Auditable)
    Plutus::Account.include Auditable
    Plutus::Account.audited organization: ->(a) { a.tenant }, label: ->(a) { a.name }, only: %w[name code description archived_at xero_type]
  end
  Plutus::Entry.include EntrySource unless Plutus::Entry.include?(EntrySource)
  Plutus::Account.has_one :bank_account, dependent: :destroy unless Plutus::Account.reflect_on_association(:bank_account)
end
