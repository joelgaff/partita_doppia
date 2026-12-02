class Api::V1::TrackingCategoriesController < Api::V1::BaseController
  def index
    @tracking_categories = paginate(Current.organization.tracking_categories.ordered).includes(:options)
  end

  def show
    @tracking_category = Current.organization.tracking_categories.find(params[:id])
  end
end
