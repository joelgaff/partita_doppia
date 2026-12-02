json.key @builder.key
json.extract! @table, :title, :subtitle
json.saved_report_id @saved.id if @saved
json.options @builder.subject_params.merge(@builder.options.to_query)
json.columns @table.columns do |column|
  json.extract! column, :label, :type
end
json.rows @table.rows do |row|
  json.kind row.kind
  json.cells row.cells.each_with_index.map { |cell, i| json_cell(cell, @table.columns[i]) }
  json.account_id row.account.id if row.account
  json.record json_record(row.record) if row.record
end
