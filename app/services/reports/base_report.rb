module Reports
  class BaseReport
    def initialize(organization:, from: nil, to: nil)
      @organization = organization
      @from = from
      @to   = to
    end

    attr_reader :organization, :from, :to

    DEBIT_NORMAL = %w[Plutus::Asset Plutus::Expense].freeze

    protected

    # { account_id => balance } for everything posted within the period, signed
    # the way the account reads (an expense grows with debits, revenue with
    # credits, a contra account the other way). One grouped query per period,
    # kept for the life of the report; accounts with nothing posted read zero.
    def balances(period)
      (@balances ||= {})[period] ||= begin
        rel = Plutus::Amount.joins(:entry, :account).where(plutus_accounts: { tenant_id: organization.id })
        rel = rel.where(plutus_entries: { date: period.from.. }) if period.from
        rel = rel.where(plutus_entries: { date: ..period.to })   if period.to
        sums = rel.group("plutus_amounts.account_id", "plutus_accounts.type", "plutus_accounts.contra", "plutus_amounts.type").sum(:amount)
        sums.each_with_object(Hash.new(BigDecimal("0"))) do |((account_id, account_type, contra, side), amount), totals|
          debit_side = side == "Plutus::DebitAmount"
          grows      = DEBIT_NORMAL.include?(account_type) ^ ActiveModel::Type::Boolean.new.cast(contra)
          totals[account_id] += grows == debit_side ? amount : -amount
        end
      end
    end

    def accounts_scope
      Plutus::Account.where(tenant: organization)
    end

    # Balance for a single account within the report's date window.
    # Uses debits_balance and credits_balance so we can constrain by entry date.
    def account_balance(account)
      debits  = amounts_for(account, Plutus::DebitAmount)
      credits = amounts_for(account, Plutus::CreditAmount)
      case account
      when Plutus::Asset, Plutus::Expense
        (debits - credits) * (account.contra ? -1 : 1)
      when Plutus::Liability, Plutus::Equity, Plutus::Revenue
        (credits - debits) * (account.contra ? -1 : 1)
      end
    end

    def amounts_for(account, klass)
      rel = klass.where(account_id: account.id).joins(:entry)
      rel = rel.where(plutus_entries: { date: from.. })   if from
      rel = rel.where(plutus_entries: { date: ..to })     if to
      rel.sum(:amount) || BigDecimal("0")
    end
  end
end
