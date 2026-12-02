# Every API controller's parent: a bearer token instead of a browser session,
# JSON whatever was asked for, and one shape for every error.
class Api::V1::BaseController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action { request.format = :json }
  rate_limit to: 300, within: 1.minute, scope: "api", with: -> { render_error :too_many_requests, "rate_limited", "Too many requests; wait a minute." }
  before_action :authenticate, :require_write_scope

  rescue_from ActiveRecord::RecordNotFound do
    render_error :not_found, "not_found", "No such record."
  end

  def not_found = render_error(:not_found, "not_found", "No such address.")

  private

  def authenticate
    token = authenticate_with_http_token { |plaintext, _options| ApiToken.authenticate(plaintext) }
    return unauthorized unless token
    Current.api_token    = token
    Current.user         = token.user
    Current.organization = token.user.organization
  end

  def unauthorized
    response.headers["WWW-Authenticate"] = %(Bearer realm="API")
    render_error :unauthorized, "unauthorized", "Send an API token: Authorization: Bearer <token>. Tokens are made under Settings."
  end

  # Anything but a read needs a token made for writing. This goes by the verb,
  # so nothing with an effect (a sync, an email) may ever answer to GET.
  def require_write_scope
    return if request.get? || request.head? || Current.api_token.write?
    render_error :forbidden, "forbidden", "This token is read-only."
  end

  def render_error(status, code, message, fields: nil)
    render json: { error: { code: code, message: message, fields: fields }.compact }, status: status
  end
end
