class Api::V1::BillsController < Api::V1::SettleableDocumentsController
  self.documentable_class = Bill
end
