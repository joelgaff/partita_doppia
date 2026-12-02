# How the API writes values: money and rates as decimal strings, never floats.
module ApiHelper
  def json_money(amount) = amount && format("%.2f", amount.zero? ? 0 : amount)   # never "-0.00"
  def json_rate(amount) = amount && format("%.4f", amount)

  # A report cell: money and percentages as decimal strings, a date as ISO, text as it is.
  def json_cell(cell, column)
    case cell
    when nil  then nil
    when Date then cell.iso8601
    when BigDecimal, Float, Integer
      column&.type == :percent ? format("%.1f", cell.round(1)) : format("%.2f", cell.round(2))
    else cell.to_s
    end
  end

  # The record behind a row or an item, as an address a caller can follow: { type: "invoice", id: 12 }.
  def json_record(record)
    return nil unless record
    type = record.is_a?(Document) ? record.documentable_type.underscore : record.class.model_name.element
    { type: type, id: record.id }
  end
end
