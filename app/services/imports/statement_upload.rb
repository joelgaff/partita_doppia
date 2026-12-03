module Imports
  # A statement file as someone hands it over: CSV, or an OFX/QFX download from
  # the bank. An OFX file names its account, so the bank account is found by its
  # last four digits when none is chosen, and it carries the statement balance.
  # The import page and the API both come through here.
  class StatementUpload
    class NoAccount < StandardError; end

    Outcome = Struct.new(:result, :bank_account, :statement_balance, :balance_at, keyword_init: true)

    def initialize(content, organization:, bank_account: nil, filename: nil)
      @content      = content.to_s
      @organization = organization
      @bank_account = bank_account
      @filename     = filename.to_s
    end

    def ofx? = @filename.match?(/\.(ofx|qfx)\z/i) || @content[0, 4000].match?(/<OFX>|OFXHEADER/i)

    def call
      return csv unless ofx?
      statement = OfxParser.parse(@content)
      bank      = @bank_account || account_for(statement)
      raise NoAccount, "Couldn't tell which bank account this is (the file says …#{statement.account_id.to_s.last(4)}). Pick one, or set that account's last four digits under Banking." unless bank
      result = BankStatementService.new(statement.rows, bank_account: bank, organization: @organization).call
      bank.update!(statement_balance: statement.ledger_balance, statement_balance_at: statement.balance_at) if statement.ledger_balance
      Outcome.new(result: result, bank_account: bank, statement_balance: statement.ledger_balance, balance_at: statement.balance_at)
    end

    private

    def csv
      raise NoAccount, "Choose a bank account for a CSV import." unless @bank_account
      Outcome.new(result: BankStatementService.new(@content, bank_account: @bank_account, organization: @organization).call, bank_account: @bank_account)
    end

    def account_for(statement)
      suffix = statement.account_id.to_s.last(4)
      return nil if suffix.blank?
      matches = @organization.bank_accounts.active.select { |bank| bank.last_four.present? && suffix == bank.last_four }
      matches.one? ? matches.first : nil
    end
  end
end
