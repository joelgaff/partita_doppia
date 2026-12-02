json.partial! "api/v1/documents/document", document: @document
unless @document.journal_entry? || @document.transfer?
  json.payments @document.payments.sort_by { |p| [ p.paid_on, p.id ] } do |payment|
    json.partial! "api/v1/payments/payment", payment: payment
  end
end
json.history @document.events.sort_by { |e| [ e.created_at, e.id ] } do |event|
  json.extract! event, :action, :details
  json.by event.actor_name
  json.at event.created_at
end
json.attachments @document.attachments do |file|
  json.filename file.filename.to_s
  json.extract! file, :content_type, :byte_size
end
