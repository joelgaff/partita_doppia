# Settings → API tokens: the keys to /api/v1. A token is shown once, on the
# page that made it; after that only its name and last four characters are.
class ApiTokensController < ApplicationController
  def index
    @token = ApiToken.new
  end

  def create
    @token = ApiToken.issue!(user: Current.user, name: token_params[:name], scope: token_params[:scope])
    @issued, @token = @token, ApiToken.new
    response.headers["Cache-Control"] = "no-store"   # the one answer that carries the token
    respond_to do |format|
      format.turbo_stream
      format.html { render :index, status: :created }
    end
  rescue ActiveRecord::RecordInvalid => e
    @token = e.record
    render :index, status: :unprocessable_entity
  end

  def destroy
    token = tokens.find(params[:id])
    token.revoke! unless token.revoked?
    redirect_to api_tokens_path, notice: "#{token.name} revoked."
  end

  private

  def tokens = ApiToken.joins(:user).where(users: { organization_id: Current.organization.id })
  helper_method :tokens

  def token_params = params.require(:api_token).permit(:name, :scope)
end
