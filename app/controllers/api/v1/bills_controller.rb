class Api::V1::BillsController < Api::V1::SettleableDocumentsController
  self.documentable_class = Bill
  self.type_fields     = %i[number due_date]
  self.document_fields = %i[billable_to_id]

  private

  def prepare(document)
    document.bill.payable_account = Current.organization.settings.payable_account
    @document = document
    refuse "can't be made yet: pick your Accounts Payable account under Settings first" if document.bill.payable_account.nil?
  end
end
