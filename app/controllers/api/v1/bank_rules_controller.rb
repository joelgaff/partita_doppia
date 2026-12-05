class Api::V1::BankRulesController < Api::V1::BaseController
  FIELDS     = [ :name, :amount_sign, :bank_account_id, :action_kind, :match_all, :account_id, :contact_id, :billable_to_id, :tax_rate_id,
                 :transfer_bank_account_id, :auto_apply, :active, { tracking_option_ids: [] } ].freeze
  CONDITIONS = %i[id field operator value value_to _destroy].freeze

  def index
    @bank_rules = paginate(Current.organization.bank_rules.ordered).preload(:conditions, :tracking_selections)
  end

  def show
    @bank_rule = rule
  end

  def create
    @bank_rule = Current.organization.bank_rules.create!(rule_fields)
    render_created @bank_rule, api_v1_bank_rule_url(@bank_rule)
  end

  # `conditions`, when sent, are the rule's conditions from then on.
  def update
    @bank_rule = rule
    @bank_rule.update!(rule_fields)
    @bank_rule.conditions.reset
    render :show
  end

  def destroy
    rule.destroy!
    head :no_content
  end

  # Run the rules over every line still waiting: one that applies itself codes its lines, the rest leave a suggestion.
  def apply
    waiting = Current.organization.bank_transactions.unmatched.where(document_id: nil).preload(:payments)
    outcome = Reconciliation::ApplyRules.new(Current.organization, waiting).call
    render json: { applied: outcome.applied, suggested: outcome.suggested }
  end

  private

  def rule = Current.organization.bank_rules.find(params[:id])

  def rule_fields
    given = fields(:bank_rule, *FIELDS, nested: { conditions: CONDITIONS }).to_h
    own_tracking!(given["tracking_option_ids"])
    return given unless given.key?("conditions")
    kept = given["conditions"].filter_map { |condition| condition["id"].presence&.to_i }
    gone = params[:id] ? rule.conditions.reject { |condition| kept.include?(condition.id) }.map { |condition| { "id" => condition.id, "_destroy" => true } } : []
    given.merge("conditions_attributes" => given.delete("conditions") + gone)
  end
end
