module Reports
  # What customers owe as at a date, by how long it has been due (see Aging).
  class AccountsReceivableAging < BaseReport
    include Aging
    BUCKETS = Aging::BUCKETS

    def title = "Receivables aging"

    private

    def party_label        = "Customer"
    def document_label     = "Invoice"
    def aging_documents    = organization.documents.posted.invoices
    def due_date_of(doc)   = doc.invoice.due_date
  end
end
