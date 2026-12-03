class Api::V1::ExpensesController < Api::V1::BankDocumentsController
  self.documentable_class = Expense
  self.document_fields = %i[billable_to_id]
end
