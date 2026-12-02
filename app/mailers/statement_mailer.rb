class StatementMailer < ApplicationMailer
  # Takes what a statement is made from rather than the statement, so the
  # mail can wait in the queue: the customer, the dates and the kind.
  def send_statement(contact, to:, period_from: nil, period_to: Date.current, kind: "activity", bcc: nil)
    @statement = Statement.new(organization: contact.organization, contact: contact, from: period_from, to: period_to, kind: kind)
    attachments[@statement.filename] = { mime_type: "application/pdf", content: StatementPdf.new(@statement).render }
    mail to: to, bcc: bcc.presence, subject: "Statement from #{@statement.organization.name}", **sender_for(@statement.organization)
  end
end
