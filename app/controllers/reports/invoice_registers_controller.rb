class Reports::InvoiceRegistersController < Reports::DocumentRegistersController
  private

  def kind = :invoice
end
