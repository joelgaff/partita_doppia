class Api::V1::BankAccountsController < Api::V1::BaseController
  FIELDS = %i[name code kind institution last_four description].freeze

  def index
    @bank_accounts = paginate(by_archived(Current.organization.bank_accounts.ordered)).includes(:account)
  end

  def show
    @bank_account = bank_account
  end

  def create
    @bank_account = Current.organization.bank_accounts.create!(fields(:bank_account, *FIELDS))
    render_created @bank_account, api_v1_bank_account_url(@bank_account)
  end

  def update
    @bank_account = bank_account
    given = fields(:bank_account, *FIELDS, :archived)
    BankAccount.transaction do
      @bank_account.update!(given.except(:archived))
      archive_or_restore(@bank_account, given[:archived])
    end
    render :show
  end

  private

  def bank_account = Current.organization.bank_accounts.find(params[:id])
end
