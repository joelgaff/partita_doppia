class Api::V1::TaxRatesController < Api::V1::BaseController
  def index
    @tax_rates = paginate(updated_since(Current.organization.tax_rates.ordered))
  end

  def show
    @tax_rate = Current.organization.tax_rates.find(params[:id])
  end
end
