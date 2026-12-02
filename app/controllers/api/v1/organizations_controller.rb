class Api::V1::OrganizationsController < Api::V1::BaseController
  def show
    @organization = Current.organization
  end
end
