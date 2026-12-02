module Reports
  # Statement lines that look like the same one imported twice: same account,
  # same day, same amount and the same payee once the bank's changing details
  # are taken out (Reconciliation::PayeeKey). Ignored lines are left out. A
  # group whose lines the bank numbered apart and that are all matched is a
  # real repeat (two coffees), not a duplicate.
  class DuplicateStatementLines < BaseReport
    include ActionView::Helpers::NumberHelper

    Group = Struct.new(:bank_account, :date, :amount, :payee, :lines, keyword_init: true)

    def title = "Duplicate statement lines"

    def groups
      @groups ||= begin
        scope = organization.bank_transactions.where.not(status: "ignored").includes(:document, :payments, bank_account: :account)
        scope = scope.where(posted_on: period.from..) if period.from
        scope = scope.where(posted_on: ..period.to)   if period.to
        scope.group_by { |l| [ l.bank_account_id, l.posted_on, l.amount, Reconciliation::PayeeKey.for_line(l) || l.display_payee.to_s.downcase.squish ] }
             .select { |_, lines| lines.size > 1 && !real_repeats?(lines) }
             .map { |(_, date, amount, payee), lines| Group.new(bank_account: lines.first.bank_account, date: date, amount: amount, payee: payee, lines: lines) }
             .sort_by { |g| [ g.date, g.bank_account.name, g.payee ] }
      end
    end

    def to_table
      rows = groups.flat_map do |group|
        heading = [ group.bank_account.name, group.date.strftime("%b %-d, %Y"), group.payee, number_to_currency(group.amount) ].join(" · ")
        [ Table::Row.new(kind: :section, cells: [ heading, nil, nil, nil, nil ]),
          *group.lines.sort_by(&:id).map { |l|
            Table::Row.new(kind: :row, record: l.document || l.payments.first, cells: [ l.posted_on, l.display_payee, l.external_id.presence || l.reference.presence, l.status.capitalize, l.amount ])
          } ]
      end
      rows = [ Table::Row.new(kind: :note, cells: [ nil, "No statement lines look like duplicates in these dates.", nil, nil, nil ]) ] if rows.empty?
      Table.new(title: title, subtitle: subtitle, rows: rows,
                columns: [ Table::Column.new(label: "Date", type: :text), Table::Column.new(label: "Statement line", type: :text, source: :record),
                           Table::Column.new(label: "Bank's id", type: :text), Table::Column.new(label: "Status", type: :text),
                           Table::Column.new(label: "Amount", type: :money) ])
    end

    private

    def real_repeats?(lines)
      ids = lines.map(&:external_id)
      ids.all?(&:present?) && ids.uniq.size == ids.size && lines.all?(&:matched?)
    end
  end
end
