class Api::V1::TransfersController < Api::V1::DocumentsController
  self.documentable_class = Transfer
  self.type_fields     = %i[from_bank_account_id to_bank_account_id]
  self.document_fields = %i[total]
  self.line_fields     = []   # an amount and two accounts; no lines
end
