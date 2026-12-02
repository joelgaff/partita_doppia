module Reports
  # The same lines as LineSource, counted when money moved rather than when a
  # document was dated. Nothing is posted for this: it is a view of the books.
  #
  # - An invoice or bill is recognised by its payments. Each payment in the
  #   period carries its share (payment ÷ document total) of every line, and
  #   of each line's tax on the tax account, dated the day it was paid.
  # - An expense or a deposit is cash already and reads as it does on accrual.
  # - A journal counts unless it is marked to stay off cash basis reports.
  # - A transfer is neither income nor expense on either basis.
  class CashBasisSource < LineSource
    SPOT = %w[Expense Deposit].freeze

    # What recognising the period's payments does to the ledger's balances,
    # { account_id => amount }: each line's share onto its own account, and the
    # payment put back on the receivable or payable it was posted against. The
    # two sides are equal, so a ledger that balanced still does.
    def settlement_balances
      totals = Hash.new(BigDecimal("0"))
      payment_lines.each { |line| totals[line.account.id] += line.amount }
      controls = Plutus::Account.where(id: recognitions.map { |document, *| document.documentable.control_account_id }.uniq).index_by(&:id)
      recognitions.each do |document, payment, _legs, _shares|
        control = controls.fetch(document.documentable.control_account_id)
        back    = side(document, payment.amount)   # the lines' side; the control account takes the other
        totals[control.id] += signed(control, debit: back[:credit], credit: back[:debit])
      end
      totals
    end

    # Each payment in the period with the lines it recognised: [ payment, [ Line, ... ] ].
    def by_payment
      recognitions.map do |document, payment, legs, shares|
        [ payment, legs.zip(shares).reject { |_, share| share.zero? }.map { |leg, share|
          build(leg[:item], document, account: leg[:account], date: payment.paid_on, **side(document, share))
        } ]
      end
    end

    private

    def all_lines = document_lines(SPOT) + journal_lines + payment_lines

    def journals = super.where(documentable_id: JournalEntry.where(cash_basis: true).select(:id))

    def payment_lines
      recognitions.flat_map do |document, payment, legs, shares|
        legs.zip(shares).reject { |_, share| share.zero? }.map do |leg, share|
          build(leg[:item], document, account: leg[:account], date: payment.paid_on, **side(document, share))
        end
      end
    end

    # Every payment in the period with the document it settled, the document's
    # legs and this payment's share of each.
    def recognitions
      @recognitions ||= settled_documents.flat_map do |document|
        legs = legs_of(document)
        paid = BigDecimal("0")
        had  = legs.map { BigDecimal("0") }
        document.payments.sort_by { |p| [ p.paid_on, p.id ] }.filter_map do |payment|
          paid  += payment.amount
          shares = shares_of(legs, had, paid / document.total, payment.amount)
          had    = had.zip(shares).map(&:sum)
          [ document, payment, legs, shares ] if in_period?(payment.paid_on)
        end
      end
    end

    # What this payment adds to each leg. A leg has had, after every payment so
    # far, its amount times the fraction paid so far, to the cent; the last leg
    # takes whatever is left of the payment. So each payment's shares add up to
    # the payment, and a document paid in full has given each leg exactly its amount.
    def shares_of(legs, had, fraction_paid, amount)
      shares = legs[0...-1].each_with_index.map { |leg, i| (leg[:amount] * fraction_paid).round(2) - had[i] }
      shares + [ amount - shares.sum ]
    end

    # A document's lines as the pieces a payment is spread over: each line's
    # amount on its account, and its tax on the tax account when it has one.
    def legs_of(document)
      document.line_items.flat_map do |item|
        legs = [ { item: item, account: item.account, amount: net_of(item, document) } ]
        tax  = item.tax_total - (legs.first[:amount] - item.amount)
        legs << { item: item, account: tax_account(item, document) || item.account, amount: tax } if tax.nonzero?
        legs
      end
    end

    def tax_account(item, document)
      document.documentable_type.in?(PURCHASES) ? item.tax_rate.asset_account : item.tax_rate.liability_account
    end

    # Posted invoices and bills with a payment in the period, each with every
    # payment it has had: a payment's share depends on the ones before it.
    def settled_documents
      paid = Payment.where(organization: organization)
      paid = paid.where(paid_on: period.from..) if period.from
      paid = paid.where(paid_on: ..period.to)   if period.to
      scope = organization.documents.posted.where(id: paid.select(:document_id)).where("documents.total > 0")
      scope = scope.where(contact_id: @contact_id) if @contact_id
      scope.includes(:payments, :documentable, line_items: [ :account, :tax_rate, :tracking_selections ]).order(:id)
    end

    def in_period?(date) = (period.from.nil? || date >= period.from) && (period.to.nil? || date <= period.to)
  end
end
