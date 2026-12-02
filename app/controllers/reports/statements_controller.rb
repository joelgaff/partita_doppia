# A customer's statement: a paper page, its PDF, and emailing the PDF.
class Reports::StatementsController < ApplicationController
  before_action :set_statement

  def show
    respond_to do |format|
      format.html
      format.pdf do
        pdf = StatementPdf.new(@statement)
        send_data pdf.render, filename: pdf.filename, type: "application/pdf", disposition: "inline"
      end
    end
  end

  def deliver
    to = params[:email].to_s.strip
    if to.match?(URI::MailTo::EMAIL_REGEXP)
      StatementMailer.send_statement(@statement.contact, to: to, period_from: @statement.from, period_to: @statement.to, kind: @statement.kind).deliver_later
      redirect_to reports_statement_path(statement_query), notice: "Statement sent to #{to}."
    else
      redirect_to reports_statement_path(statement_query), alert: "That doesn't look like an email address."
    end
  end

  private

  def set_statement
    contact = Current.organization.contacts.find_by(id: params[:contact_id]) or return head :not_found
    @statement = Statement.new(organization: Current.organization, contact: contact, from: date_param(:from), to: date_param(:to) || Date.current, kind: params[:kind])
  end

  def statement_query
    { contact_id: @statement.contact.id, from: params[:from].presence, to: params[:to].presence, kind: params[:kind].presence }.compact
  end
  helper_method :statement_query
end
