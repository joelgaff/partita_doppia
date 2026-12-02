class Api::V1::TaxRatesController < Api::V1::BaseController
  FIELDS = %i[name rate xero_tax_type liability_account_id asset_account_id].freeze

  def index
    @tax_rates = paginate(updated_since(Current.organization.tax_rates.ordered))
  end

  def show
    @tax_rate = tax_rate
  end

  def create
    @tax_rate = Current.organization.tax_rates.create!(fields(:tax_rate, *FIELDS))
    render_created @tax_rate, api_v1_tax_rate_url(@tax_rate)
  end

  def update
    @tax_rate = tax_rate
    @tax_rate.update!(fields(:tax_rate, *FIELDS))
    render :show
  end

  def destroy
    tax_rate.destroy!
    head :no_content
  end

  private

  def tax_rate = Current.organization.tax_rates.find(params[:id])
end
