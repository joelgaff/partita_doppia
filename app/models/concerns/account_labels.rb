# How a ledger account is written: "200 Sales" in running text and report
# rows, "200 — Sales (Revenue)" in a picker. One place, so every list and
# report names an account the same way.
module AccountLabels
  extend ActiveSupport::Concern

  def label = [ code, name ].compact_blank.join(" ")

  # `kind: false` leaves the type off, where every choice is of one type.
  def picker_label(kind: true)
    [ ("#{code} —" if code.present?), name, ("(#{type.demodulize})" if kind) ].compact.join(" ")
  end
end
