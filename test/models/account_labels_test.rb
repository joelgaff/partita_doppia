require "test_helper"

class AccountLabelsTest < ActiveSupport::TestCase
  setup { @org = organizations(:one) }

  test "an account is labelled by its code and name, or its name when it has no code" do
    assert_equal "200 Sales", Plutus::Revenue.new(tenant: @org, name: "Sales", code: "200").label
    assert_equal "Sales",     Plutus::Revenue.new(tenant: @org, name: "Sales", code: "").label
  end

  test "in a picker it also says what kind of account it is" do
    assert_equal "200 — Sales (Revenue)", Plutus::Revenue.new(tenant: @org, name: "Sales", code: "200").picker_label
    assert_equal "Sales (Revenue)",       Plutus::Revenue.new(tenant: @org, name: "Sales").picker_label
    assert_equal "200 — Sales",           Plutus::Revenue.new(tenant: @org, name: "Sales", code: "200").picker_label(kind: false)
  end
end
