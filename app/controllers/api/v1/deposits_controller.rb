class Api::V1::DepositsController < Api::V1::BankDocumentsController
  self.documentable_class = Deposit
end
