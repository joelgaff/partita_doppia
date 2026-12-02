module Reports
  # What is owed to vendors as at a date, by how long it has been due (see
  # Aging). Bills on the payable account Settings names.
  class AccountsPayableAging < BaseReport
    include Aging
    BUCKETS = Aging::BUCKETS

    def title = "Payables aging"

    private

    def party_label      = "Vendor"
    def document_label   = "Bill"
    def due_date_of(doc) = doc.bill.due_date || doc.date + Bill::TERMS

    def aging_documents
      payable = organization.settings.payable_account or return organization.documents.none
      organization.documents.posted.bills.where(documentable_id: Bill.where(payable_account_id: payable.id).select(:id))
    end
  end
end
