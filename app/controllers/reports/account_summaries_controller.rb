# One account by month: the general ledger's page, for a report that always takes a single account.
class Reports::AccountSummariesController < Reports::GeneralLedgersController
  private

  def every_account? = false
  def subject        = { account: @account }
end
