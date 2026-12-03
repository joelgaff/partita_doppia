class Api::V1::TrackingCategoriesController < Api::V1::BaseController
  def index
    @tracking_categories = paginate(Current.organization.tracking_categories.ordered).includes(:options)
  end

  def show
    @tracking_category = category
  end

  def create
    @tracking_category = Current.organization.tracking_categories.create!(category_fields)
    render_created @tracking_category, api_v1_tracking_category_url(@tracking_category)
  end

  # An option sent with its id is changed, one without is added; `_destroy: true` removes one.
  def update
    @tracking_category = category
    @tracking_category.update!(category_fields)
    @tracking_category.options.reset
    render :show
  end

  def destroy
    doomed = category
    if doomed.selections.exists?
      doomed.errors.add(:base, "is in use on lines; deactivate it instead")
      raise ActiveRecord::RecordInvalid.new(doomed)
    end
    doomed.destroy!
    head :no_content
  end

  private

  def category = Current.organization.tracking_categories.find(params[:id])

  def category_fields
    given = fields(:tracking_category, :name, :active, nested: { options: %i[id name active position _destroy] }).to_h
    return given unless given.key?("options")
    # An option named only by its id keeps its name: the model drops a nameless one as an empty form row.
    names = params[:id] ? category.options.to_h { |option| [ option.id.to_s, option.name ] } : {}
    given["options_attributes"] = given.delete("options").map { |option| { "name" => names[option["id"].to_s] }.compact.merge(option) }
    given
  end
end
