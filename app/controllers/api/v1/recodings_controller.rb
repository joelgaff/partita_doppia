# Find and recode: the lines on one account, narrowed as the page narrows them
# (GET); then move the named lines to another account, flag their documents as
# billable to a customer, or both (POST), all or nothing.
class Api::V1::RecodingsController < Api::V1::BaseController
  FIND = %i[account_id from to customer_id vendor_id kind].freeze

  def index
    @recoding = Recoding.new(params.permit(*FIND).to_h.merge(organization: Current.organization))
    raise ActiveRecord::RecordInvalid.new(@recoding) unless @recoding.valid?
  end

  def create
    given = fields(:recoding, *FIND, :to_account_id, :bill_to, { line_keys: [] })
    raise InvalidParameter, "line_keys is required: the keys of the lines to recode, from GET /recodings." if given[:line_keys].blank?
    result = Recoding.new(given.to_h.merge(organization: Current.organization, line_keys: Array(given[:line_keys]))).apply!
    render json: result.to_h, status: :created
  end
end
