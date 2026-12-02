require "test_helper"

class ApiTokenTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    Current.organization = @user.organization
  end

  test "issuing gives the token once and keeps only its digest" do
    token = ApiToken.issue!(user: @user, name: "Laptop")

    assert_match(/\Apd_[A-Za-z0-9]{40}\z/, token.plaintext)
    assert_equal "read", token.scope
    assert_equal token.plaintext.last(4), token.last_four
    assert_not_includes token.attributes.values.map(&:to_s), token.plaintext
    assert_nil ApiToken.find(token.id).plaintext, "it can't be read back"
  end

  test "a token is found by its plaintext, and only while it is live" do
    token = ApiToken.issue!(user: @user, name: "Laptop")

    assert_equal token, ApiToken.authenticate(token.plaintext)
    assert_nil ApiToken.authenticate("pd_" + "x" * 40)
    assert_nil ApiToken.authenticate("")
    assert_nil ApiToken.authenticate(nil)

    token.revoke!
    assert_nil ApiToken.authenticate(token.plaintext)
    assert token.revoked?
  end

  test "authenticating notes when the token was last used, at most once a minute" do
    token = ApiToken.issue!(user: @user, name: "Laptop")
    travel_to Time.zone.local(2026, 5, 1, 10, 0, 0) do
      ApiToken.authenticate(token.plaintext)
      assert_equal Time.zone.local(2026, 5, 1, 10, 0, 0), token.reload.last_used_at
    end
    travel_to Time.zone.local(2026, 5, 1, 10, 0, 30) do
      ApiToken.authenticate(token.plaintext)
      assert_equal Time.zone.local(2026, 5, 1, 10, 0, 0), token.reload.last_used_at
    end
    travel_to Time.zone.local(2026, 5, 1, 10, 2, 0) do
      ApiToken.authenticate(token.plaintext)
      assert_equal Time.zone.local(2026, 5, 1, 10, 2, 0), token.reload.last_used_at
    end
  end

  test "a token needs a name and a scope it knows" do
    assert_raises(ActiveRecord::RecordInvalid) { ApiToken.issue!(user: @user, name: "") }
    assert_raises(ActiveRecord::RecordInvalid) { ApiToken.issue!(user: @user, name: "Laptop", scope: "admin") }
    assert ApiToken.issue!(user: @user, name: "Agent", scope: "write").write?
    assert_not ApiToken.issue!(user: @user, name: "Reader").write?
  end

  test "making and revoking a token are in the history, the token itself never" do
    Current.user = @user
    token = ApiToken.issue!(user: @user, name: "Laptop")
    token.revoke!

    events = AuditEvent.where(subject_type: "ApiToken").order(:id)
    assert_equal %w[created updated], events.map(&:action)
    assert_equal [ "Laptop", "Laptop" ], events.map(&:subject_label)
    assert_equal "API tokens", events.first.kind
    assert_includes events.last.changed_fields.keys, "revoked_at"
    assert_no_match(/#{token.plaintext}|#{token.token_digest}/, events.map { |e| e.changed_fields.to_json }.join)
  end

  test "a person's tokens go with them" do
    token = ApiToken.issue!(user: @user, name: "Laptop")
    @user.destroy!
    assert_nil ApiToken.authenticate(token.plaintext)
  end
end
