class Api::V1::ExpensesController < Api::V1::BankDocumentsController
  self.documentable_class = Expense
end
