module Budgets
  # Saves the Budget Manager's grid: { account_id => { "YYYY-MM" => amount } }
  # as the form posts it. A cell with a figure is created or changed, a blank
  # one is removed, and a cell that isn't in the grid is left as it was. All
  # or nothing: one unreadable cell and the budget is untouched.
  class SaveGrid
    Result = Struct.new(:created, :updated, :removed, :errors, keyword_init: true) do
      def ok? = errors.empty?
    end

    def initialize(budget, cells)
      @budget, @cells = budget, cells.to_h
    end

    def call
      result   = Result.new(created: 0, updated: 0, removed: 0, errors: [])
      accounts = Plutus::Account.where(tenant: @budget.organization, id: @cells.keys).index_by { |a| a.id.to_s }
      existing = @budget.lines.where(account_id: accounts.values).index_by { |line| [ line.account_id, line.month ] }

      Budget.transaction do
        @cells.each do |account_id, by_month|
          account = accounts[account_id.to_s] or next result.errors << "Account #{account_id} is not in this organisation's chart"
          by_month.to_h.each do |key, raw|
            month = month_for(key) or next result.errors << "#{account.name}: #{key.inspect} is not a month"
            line  = existing[[ account.id, month ]]
            if raw.to_s.strip.empty?
              next unless line
              line.destroy!
              result.removed += 1
            elsif (amount = amount_for(raw)).nil?
              result.errors << "#{account.name}, #{month.strftime('%b %Y')}: #{raw.to_s.inspect} is not an amount"
            elsif line.nil?
              @budget.lines.create!(account: account, month: month, amount: amount)
              result.created += 1
            elsif line.amount != amount
              line.update!(amount: amount)
              result.updated += 1
            end
          end
        end
        raise ActiveRecord::Rollback unless result.ok?
      end
      result.ok? ? result : Result.new(created: 0, updated: 0, removed: 0, errors: result.errors)
    end

    private

    def month_for(key)
      Date.strptime(key.to_s, "%Y-%m")
    rescue Date::Error
      nil
    end

    # "1,300.50", "$40" and "(25)" are amounts; anything else is not.
    def amount_for(raw)
      text = raw.to_s.strip.delete(",$ ")
      text = "-#{text[1..-2]}" if text.start_with?("(") && text.end_with?(")")
      text.match?(/\A-?\d*\.?\d+\z/) ? BigDecimal(text).round(2) : nil
    end
  end
end
