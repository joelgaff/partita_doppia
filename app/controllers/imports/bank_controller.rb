class Imports::BankController < ApplicationController
  before_action :load_accounts

  def new
  end

  # CSV, or an OFX/QFX download from the bank. An OFX file names its account,
  # so the bank account is picked by last four digits when not chosen.
  def create
    file = params[:file]
    if file.blank?
      flash.now[:alert] = "Choose a statement file."
      return render :new, status: :unprocessable_entity
    end

    upload  = Imports::StatementUpload.new(file.read, organization: Current.organization, bank_account: chosen_account,
                                           filename: file.respond_to?(:original_filename) ? file.original_filename : nil)
    outcome = upload.call
    result, bank_account = outcome.result, outcome.bank_account
    extra = outcome.statement_balance ? " Statement balance #{helpers.money(outcome.statement_balance)} as at #{outcome.balance_at}." : ""

    msg = "Imported #{result.imported}, duplicates skipped #{result.duplicates}."
    msg += " #{result.rules_applied} categorized by rules." if result.rules_applied.positive?
    msg += " #{result.rules_suggested} with a rule suggestion." if result.rules_suggested.positive?
    msg += extra
    msg += " Errors: #{result.errors.first(5).join('; ')}" if result.errors.any?
    redirect_to bank_transactions_path(bank_account_id: bank_account.id), notice: msg
  rescue Imports::OfxParser::ParseError, Imports::StatementUpload::NoAccount => e
    flash.now[:alert] = e.message
    render :new, status: :unprocessable_entity
  end

  private

  def load_accounts
    @bank_accounts = Current.organization.bank_accounts.active.ordered.to_a
  end

  def chosen_account
    @bank_accounts.find { |a| a.id.to_s == params[:bank_account_id].to_s }
  end
end
