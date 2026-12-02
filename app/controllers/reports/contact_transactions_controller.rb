class Reports::ContactTransactionsController < Reports::BaseController
  def show
    report_options
    @contacts = Current.organization.contacts.order(Arel.sql("lower(name)")).to_a
    @contact  = @contacts.find { |c| c.id.to_s == params[:contact_id].to_s } || @contacts.first
    return nothing_to_report unless @contact
    render_report Reports::ContactTransactions.new(organization: Current.organization, contact: @contact, options: @options.merge(contact_id: nil))
  end

  protected

  def report_type = "contact_transactions"
end
