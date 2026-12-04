module Reconciliation
  # Take a line's suggestion up: the OK on the reconcile page, and the API's
  # accept. Nothing is trusted from whoever asked but which suggestion they
  # mean; the books are read again before anything is made.
  class AcceptSuggestion
    KINDS = %w[rule document transfer_side transfer_pair memory].freeze

    # said: what was said for this line only. `billable_to` being there at all
    # (empty included) is the say; without it, last time's customer stands.
    def initialize(txn, kind:, target_id: nil, said: {})
      @txn       = txn
      @kind      = kind.to_s
      @target_id = target_id
      @said      = said.to_h.symbolize_keys.slice(:billable_to)
    end

    def call
      org = @txn.organization
      case @kind
      when "document", "transfer_side"
        MatchDocument.new(@txn, org.documents.find(@target_id)).call
      when "transfer_pair"
        CreateTransfer.new(@txn, other_bank_account: org.bank_transactions.find(@target_id).bank_account).call
      when "rule"
        org.bank_rules.find(@target_id).apply!(@txn, billable_to: @said[:billable_to])
      when "memory"
        # Re-read the books rather than trust the asker: the coding must still be confident.
        hit = Memory.new(org, [ @txn ]).for(@txn)
        raise MatchDocument::Mismatch, "the books no longer agree on this payee; use Create" unless hit&.confident?
        Categorize.new(@txn, **hit.coding.merge(@said), via: "memory").call
      else
        raise MatchDocument::Mismatch, "unknown suggestion"
      end
    end
  end
end
