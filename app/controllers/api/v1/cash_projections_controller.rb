class Api::V1::CashProjectionsController < Api::V1::BaseController
  def show
    @projection = Reports::CashProjection.new(organization: Current.organization, days: params[:days], bank_account_ids: params[:bank_account_ids])
  end
end
