# How the API writes values: money and rates as decimal strings, never floats.
module ApiHelper
  def money(amount) = amount && format("%.2f", amount)
  def rate(amount)  = amount && format("%.4f", amount)
end
