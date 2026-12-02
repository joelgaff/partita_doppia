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
          grows_on_debit = DEBIT_NORMAL.include?(account_type) ^ ActiveModel::Type::Boolean.new.cast(contra)
          totals[account_id] += grows_on_debit == debit_side ? amount : -amount
        end
      end
    end

    # Whether a debit makes this account's balance larger.
    def debit_grows?(account) = DEBIT_NORMAL.include?(account.type) ^ account.contra

    def accounts_scope
      Plutus::Account.where(tenant: organization)
    end

    # The report's own window, as the period its single column covers.
    def period = @period ||= Period.new(from: from, to: to)
  end
end
