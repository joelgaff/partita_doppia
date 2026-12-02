# The short-term cash projection: a page of its own rather than a report table.
class Reports::CashProjectionsController < ApplicationController
  def show
    @projection = Reports::CashProjection.new(organization: Current.organization, days: params[:days], bank_account_ids: params[:bank_account_ids])
    @bank_accounts = Current.organization.bank_accounts.active.where.not(kind: "credit_card").ordered.to_a
  end
end
