class Api::V1::AccountsController < Api::V1::BaseController
  TYPES = %w[asset liability equity revenue expense].freeze

  def index
    scope = by_archived(accounts.order(:code, :name))
    type  = choice(:type, TYPES)
    scope = scope.where(type: "Plutus::#{type.capitalize}") if type
    scope = scope.matching(params[:q]) if params[:q].present?
    @accounts = paginate(updated_since(scope)).includes(:bank_account)
  end

  def show
    @account = accounts.find(params[:id])
  end

  # The type picks the kind of account, and is fixed from then on.
  def create
    given    = fields(:account, :type, :name, :code, :description, :report_section)
    klass    = TYPES.include?(given[:type].to_s) ? Plutus.const_get(given[:type].capitalize) : Plutus::Expense
    @account = klass.new(tenant: Current.organization, **cleaned(given.slice(:name, :code, :description)))
    @account.errors.add(:type, "must be one of: #{TYPES.join(', ')}") unless TYPES.include?(given[:type].to_s)
    section!(@account, given[:report_section])
    raise ActiveRecord::RecordInvalid.new(@account) if @account.errors.any?
    @account.save!
    render_created @account, api_v1_account_url(@account)
  end

  # Its type stays as it was made: changing it would move its history between reports.
  def update
    @account = accounts.find(params[:id])
    given    = fields(:account, :name, :code, :description, :billing_income_account_id, :report_section, :archived)
    if @account.bank_account && given.except(:archived).present?
      @account.errors.add(:base, "is the ledger side of a bank account; change it under bank accounts")
      raise ActiveRecord::RecordInvalid.new(@account)
    end
    section!(@account, given[:report_section])
    raise ActiveRecord::RecordInvalid.new(@account) if @account.errors.any?
    Plutus::Account.transaction do
      @account.update!(cleaned(given.slice(:name, :code, :description, :billing_income_account_id)))
      archive_or_restore(@account, given[:archived])
    end
    render :show
  end

  private

  def accounts = Current.organization.plutus_accounts

  def cleaned(given) = given.to_h.symbolize_keys.transform_values { |value| value.to_s.strip.presence }

  # The section of the profit and loss it prints under: one of its own side's.
  def section!(account, section)
    return if section.blank?
    type = AccountSections::TYPE_FOR[section.to_s.to_sym] && account.xero_type_for_section(AccountSections::TYPE_FOR[section.to_s.to_sym])
    return account.xero_type = type if type
    own = AccountSections::SIDES.fetch(account.type, [])
    account.errors.add(:base, own.any? ? "Report section must be one of: #{own.join(', ')}" : "Report section is only for income and expense accounts")
  end
end
