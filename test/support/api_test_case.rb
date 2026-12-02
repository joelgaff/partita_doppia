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

  def json  = response.parsed_body
  def names = json.map { |row| row["name"] }

  # Another organization, to check nothing of theirs is ever served.
  def stranger_org = @stranger_org ||= Organization.create!(name: "Stranger")
end
