# Statement lines, as the bank sent them, with what each was matched to.
class Api::V1::BankTransactionsController < Api::V1::BaseController
  PRINTED = %i[document payments bank_account bank_rule].freeze   # what a line's JSON and its suggestion read

  def index
    scope  = lines.order(posted_on: :desc, id: :desc)
    status = choice(:status, BankTransaction::STATUSES)
    scope  = scope.where(status: status) if status
    scope  = scope.where(bank_account_id: params[:bank_account_id]) if params[:bank_account_id].present?
    scope  = scope.matching(params[:q]) if params[:q].present?
    @bank_transactions = paginate(updated_since(between_dates(scope, :posted_on))).preload(*PRINTED)
  end

  def show
    @bank_transaction = lines.find(params[:id])
  end

  # What the app would do with the line, best first: a rule, a document or transfer it matches, what the
  # books remember about the payee. The reconcile page's own list.
  def suggestions
    @suggestions = suggestions_for(line)
  end

  # ── Reconciling a line. Each answers the line as it now stands. ──

  before_action :line, only: %i[suggestions accept_suggestion match allocate categorize transfer ignore unmatch]   # not found comes before anything about the body
  rescue_from(Reconciliation::MatchDocument::Mismatch) { |e| render_error :unprocessable_entity, "invalid", "#{e.message.sub(/\A[a-z]/, &:upcase).delete_suffix('.')}." }

  # Take up a suggestion the line has now, and only a confident one: the page's OK. Anything less sure
  # is the caller's own judgement, and goes through match or categorize under its own name.
  def accept_suggestion
    given = fields(:accept_suggestion, :kind, :target_id, :billable_to)
    kind  = given[:kind].to_s
    raise InvalidParameter, "kind must be one of #{Reconciliation::AcceptSuggestion::KINDS.join(', ')}." unless Reconciliation::AcceptSuggestion::KINDS.include?(kind)
    raise InvalidParameter, "target_id is required for a #{kind} suggestion." if kind != "memory" && given[:target_id].blank?
    raise InvalidParameter, "billable_to goes with a rule or memory suggestion, which make a cost; a #{kind} suggestion makes none." if given.key?(:billable_to) && !kind.in?(%w[rule memory])
    reconcile do
      offered = suggestions_for(line).find { |s| s.kind.to_s == kind && s.target&.id.to_s == given[:target_id].to_s }
      raise Reconciliation::MatchDocument::Mismatch, "that is not a confident suggestion for this line; use match or categorize" unless offered&.confident?
      Reconciliation::AcceptSuggestion.new(line, kind: kind, target_id: given[:target_id], said: given).call
    end
  end

  # Settle an invoice or bill with the line (or `amount` of it), or link the expense, deposit or transfer it already is.
  def match
    given = fields(:match, :document_id, :amount)
    raise InvalidParameter, "document_id is required." if given[:document_id].blank?
    amount = amount!(given[:amount], :amount)
    reconcile { Reconciliation::MatchDocument.new(line, Current.organization.documents.find(given[:document_id]), amount: amount).call }
  end

  # Split the line across several invoices or bills, the rest into a new expense or deposit.
  def allocate
    given = fields(:allocate, nested: { allocations: %i[document_id amount], remainder: [ :account_id, :tax_rate_id, :contact_name, { tracking_option_ids: [] } ] })
    allocations = Array(given[:allocations]).map(&:to_h)
    allocations.each do |allocation|
      Current.organization.documents.find(allocation["document_id"])
      allocation["amount"] = amount!(allocation["amount"], "allocations amount").to_s if allocation.key?("amount")
    end
    remainder = given[:remainder]&.to_h
    owned!(remainder) if remainder
    reconcile { Reconciliation::Allocate.new(line, allocations: allocations, remainder: remainder).call }
  end

  # Make the expense (money out) or deposit (money in) the line is, and link it.
  def categorize
    given = fields(:categorize, :account_id, :tax_rate_id, :contact_name, :memo, :billable_to, { tracking_option_ids: [] })
    owned!(given)
    reconcile do
      Reconciliation::Categorize.new(line, account: Current.organization.plutus_accounts.find(given[:account_id]),
                                           tax_rate: given[:tax_rate_id].presence && Current.organization.tax_rates.find(given[:tax_rate_id]),
                                           contact_name: given[:contact_name], memo: given[:memo], billable_to: given[:billable_to],
                                           tracking_option_ids: given[:tracking_option_ids]).call
    end
  end

  # The line is one side of a move between your own accounts: link the transfer, or make it.
  def transfer
    given = fields(:transfer, :other_bank_account_id, :transfer_document_id)
    reconcile do
      if given[:transfer_document_id].present?
        Reconciliation::MatchDocument.new(line, Current.organization.documents.transfers.find(given[:transfer_document_id])).call
      else
        Reconciliation::CreateTransfer.new(line, other_bank_account: Current.organization.bank_accounts.active.find(given[:other_bank_account_id])).call
      end
    end
  end

  def ignore
    raise Reconciliation::MatchDocument::Mismatch, "this line is already #{line.status}" unless line.unmatched?
    reconcile { line.update!(status: "ignored") }
  end

  def unmatch
    reconcile { Reconciliation::Unmatch.new(line).call }
  end

  private

  def line = @line ||= lines.find(params[:id])

  # Only a line still waiting has any. The suggester is built once for everything a response prints.
  def suggestions_for(txn) = txn.unmatched? ? suggester.for(txn) : []
  helper_method :suggestions_for

  def suggester
    @suggester ||= begin
      waiting = [ *@bank_transactions, @bank_transaction, @line ].compact.uniq.select(&:unmatched?)
      org     = Current.organization
      Reconciliation::Suggester.new(org, waiting, candidates: Reconciliation::Candidates.new(org, waiting), memory: Reconciliation::Memory.new(org, waiting))
    end
  end

  def reconcile
    yield
    @suggester = nil   # what was suggested before is not what is suggested now
    @bank_transaction = lines.preload(*PRINTED).find(line.id)
    render :show
  end

  # The ids a coding names must be this organization's.
  def owned!(coding)
    Current.organization.plutus_accounts.find(coding["account_id"]) if coding["account_id"].present?
    Current.organization.tax_rates.find(coding["tax_rate_id"])      if coding["tax_rate_id"].present?
    own_tracking!(coding["tracking_option_ids"])
  end

  def lines = Current.organization.bank_transactions
end
