# An API request test: one organization, a read token, and the JSON that came back.
class ApiTestCase < ActionDispatch::IntegrationTest
  setup do
    @org = organizations(:one)
    Organization.where.not(id: @org.id).destroy_all
    Current.organization = @org
    @api_token = ApiToken.issue!(user: users(:one), name: "Tests")
  end

  def api_get(path, **params)
    get "/api/v1#{path}", params: params, headers: { "Authorization" => "Bearer #{@api_token.plaintext}" }
  end

  # Writes go out as JSON with a token made for writing; `token:` sends another (a read token, to be refused).
  %i[post patch put delete].each do |verb|
    define_method("api_#{verb}") do |path, body = nil, token: write_token, headers: {}|
      public_send(verb, "/api/v1#{path}", params: body&.to_json,
                  headers: { "Authorization" => "Bearer #{token.plaintext}", "Content-Type" => "application/json" }.merge(headers))
    end
  end

  def write_token = @write_token ||= ApiToken.issue!(user: users(:one), name: "Writer", scope: "write")

  def assert_refused(code, message = nil, status: :unprocessable_entity)
    assert_response status, response.body.first(200)
    assert_equal code, json.dig("error", "code")
    assert_match(message, json.dig("error", "message")) if message
  end

  def json  = response.parsed_body
  def names = json.map { |row| row["name"] }

  # Another organization, to check nothing of theirs is ever served.
  def stranger_org = @stranger_org ||= Organization.create!(name: "Stranger")
end
