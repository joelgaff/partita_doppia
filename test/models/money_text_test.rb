require "test_helper"

class MoneyTextTest < ActiveSupport::TestCase
  test "amounts as people and spreadsheets write them are read as decimals" do
    { "1,300.50" => "1300.5", "$40" => "40", " 12 " => "12", "(25)" => "-25", "-7.129" => "-7.13", ".5" => "0.5", 3 => "3", BigDecimal("2.5") => "2.5" }.each do |text, amount|
      assert_equal BigDecimal(amount), MoneyText.parse(text), text.inspect
    end
  end

  test "anything else is nil, a blank included" do
    [ nil, "", "  ", "lots", "1.2.3", "12abc", "--4" ].each { |text| assert_nil MoneyText.parse(text), text.inspect }
  end
end
