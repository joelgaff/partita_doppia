# A customer's statement for a period, as it is shown, printed and emailed.
# "activity" is what happened: the balance the period opened on, each invoice
# and payment, and what is owed at the end. "outstanding" is only what is
# still unpaid at the end date. Both are read from the reports that already
# say so (Reports::ContactActivity, Reports::AccountsReceivableAging).
class Statement
  KINDS = %w[activity outstanding].freeze
  Line  = Struct.new(:date, :label, :reference, :amount, :balance, keyword_init: true)

  attr_reader :organization, :contact, :from, :to, :kind

  def initialize(organization:, contact:, to: Date.current, from: nil, kind: "activity")
    @organization, @contact, @to = organization, contact, to
    @kind = KINDS.include?(kind.to_s) ? kind.to_s : "activity"
    @from = from || to.beginning_of_month
  end

  def activity? = kind == "activity"
  def period    = Reports::Period.new(from: from, to: to)
  def title     = "Statement for #{contact.name}, #{activity? ? period.label : "as at #{to.strftime('%b %-d, %Y')}"}"
  def filename  = "statement-#{contact.name.parameterize.presence || contact.id}-#{to.iso8601}.pdf"

  # What was owed when the period opened; an outstanding statement has no opening.
  def opening = activity? ? (block&.opening || BigDecimal("0")) : nil

  def lines
    @lines ||= if activity?
      (block&.lines || []).map { |l| Line.new(date: l.date, label: l.label, reference: l.reference, amount: l.amount, balance: l.balance) }
    else
      running = BigDecimal("0")
      outstanding.map { |e| Line.new(date: e.date, label: e.document.label, reference: "Due #{e.due_date.strftime('%b %-d, %Y')}", amount: e.due, balance: running += e.due) }
    end
  end

  # What the customer owes at the end date.
  def balance = lines.last&.balance || opening || BigDecimal("0")

  private

  def block
    return @block if defined?(@block)
    options = Reports::Options.from_params({ from: from.iso8601, to: to.iso8601, contact_id: contact.id.to_s })
    @block  = Reports::ContactActivity.new(organization: organization, side: :receivable, options: options).blocks.first
  end

  def outstanding
    Reports::AccountsReceivableAging.new(organization: organization, as_of: to).entries
                                    .select { |e| e.document.contact_id == contact.id }.sort_by { |e| [ e.date, e.document.id ] }
  end
end
