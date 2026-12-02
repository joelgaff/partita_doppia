class Api::V1::MeController < Api::V1::BaseController
  def show
    @user, @token = Current.user, Current.api_token
  end
end
