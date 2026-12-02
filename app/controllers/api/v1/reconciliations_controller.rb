# Where reconciliation stands: each bank account's books beside its statement.
class Api::V1::ReconciliationsController < Api::V1::BaseController
  def show
    @rows = Reconciliation::Summary.new(Current.organization).rows
  end
end
