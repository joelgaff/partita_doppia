# Reads an amount the way people and spreadsheets write one: "1,300.50",
# "$40", "(25)" for a negative. Anything else is nil, a blank included, so the
# caller decides what an unreadable amount means.
module MoneyText
  FORMAT = /\A-?\d*\.?\d+\z/

  def self.parse(text, round: 2)
    return text.to_d.then { |d| round ? d.round(round) : d } if text.is_a?(Numeric)
    plain = text.to_s.strip.delete(",$ ")
    plain = "-#{plain[1..-2]}" if plain.start_with?("(") && plain.end_with?(")")
    return nil unless plain.match?(FORMAT)
    round ? BigDecimal(plain).round(round) : BigDecimal(plain)
  end
end
