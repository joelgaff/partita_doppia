require "test_helper"

class BankRuleTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:one)
    Current.organization = @org
    @bank    = create_bank_account(@org, name: "Checking")
    @hosting = Plutus::Expense.create!(tenant: @org, name: "Hosting")
    @cf      = @org.contacts.create!(name: "Cloudflare", kind: "vendor")
  end

  def line(amount, payee: "", description: "LINE", bank: @bank)
    @org.bank_transactions.new(organization: @org, bank_account: bank, posted_on: Date.current, amount: amount, payee: payee, description: description)
  end

  def rule(**attrs)
    @org.bank_rules.create!({ name: "r", match_kind: "contains", pattern: "cloudflare", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf }.merge(attrs))
  end

  test "contains, starts_with and regex match case-insensitively over payee and description" do
    assert rule.matches?(line(-8, payee: "CLOUDFLARE INC"))
    assert rule.matches?(line(-8, description: "pos purchase cloudflare"))
    assert_not rule.matches?(line(-8, description: "AWS"))
    assert rule(match_kind: "starts_with", pattern: "sq *").matches?(line(-8, description: "SQ *COFFEE"))
    assert_not rule(match_kind: "starts_with", pattern: "coffee").matches?(line(-8, description: "SQ *COFFEE"))
    assert rule(match_kind: "regex", pattern: "gusto|payroll").matches?(line(-8, payee: "GUSTO"))
  end

  test "direction and bank account narrow a rule" do
    assert_not rule(amount_sign: "in").matches?(line(-8, payee: "cloudflare"))
    assert rule(amount_sign: "out").matches?(line(-8, payee: "cloudflare"))
    other = create_bank_account(@org, name: "Savings", kind: "savings")
    assert_not rule(bank_account: other).matches?(line(-8, payee: "cloudflare"))
  end

  test "a bad regex is rejected, and a slow one fails closed" do
    r = @org.bank_rules.build(name: "x", match_kind: "regex", pattern: "(", action_kind: "Expense", account: @hosting, contact: @cf)
    assert_not r.valid?
    assert_includes r.errors.full_messages.join, "regex"
    slow = rule(match_kind: "regex", pattern: "(a+)+$")
    assert_not slow.matches?(line(-8, description: "a" * 40 + "!"))
  end

  test "an action needs a target" do
    assert_not @org.bank_rules.build(name: "x", pattern: "p", action_kind: "Expense").valid?
    assert_not @org.bank_rules.build(name: "x", pattern: "p", action_kind: "Transfer").valid?
    assert @org.bank_rules.build(name: "x", pattern: "p", action_kind: "Transfer", transfer_bank_account: @bank).valid?
  end

  # ── Several conditions on one rule ─────────────────────────────────────────

  def conditioned(match_all: true, **attrs)
    @org.bank_rules.create!({ name: "r", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf, match_all: match_all,
                              conditions_attributes: [ { field: "text", operator: "contains", value: "lyft" },
                                                       { field: "amount", operator: "more_than", value: "20" } ] }.merge(attrs))
  end

  test "a rule holds when all its conditions hold, or when any does, as asked" do
    all = conditioned
    assert all.matches?(line(-25, payee: "LYFT *RIDE"))
    assert_not all.matches?(line(-10, payee: "LYFT *RIDE")), "amount fails"
    assert_not all.matches?(line(-25, payee: "UBER")), "text fails"

    any = conditioned(match_all: false)
    assert any.matches?(line(-10, payee: "LYFT *RIDE"))
    assert any.matches?(line(-25, payee: "UBER"))
    assert_not any.matches?(line(-10, payee: "UBER"))
  end

  test "amount conditions compare the size of the amount, whichever way the money went" do
    more = @org.bank_rules.create!(name: "big", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                    conditions_attributes: [ { field: "amount", operator: "more_than", value: "1000" } ])
    assert more.matches?(line(-1500))
    assert more.matches?(line(1500))
    assert_not more.matches?(line(-999.99))

    between = @org.bank_rules.create!(name: "mid", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                       conditions_attributes: [ { field: "amount", operator: "between", value: "10", value_to: "20" } ])
    assert between.matches?(line(-15))
    assert between.matches?(line(-20))
    assert_not between.matches?(line(-20.01))

    exact = @org.bank_rules.create!(name: "exact", amount_sign: "out", action_kind: "Expense", account: @hosting, contact: @cf,
                                     conditions_attributes: [ { field: "amount", operator: "equals", value: "14.99" } ])
    assert exact.matches?(line(-14.99))
    assert_not exact.matches?(line(14.99)), "direction is still the rule's scope"
  end

  test "a condition can look at one field alone" do
    payee = @org.bank_rules.create!(name: "p", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                     conditions_attributes: [ { field: "payee", operator: "contains", value: "gusto" } ])
    assert payee.matches?(line(-8, payee: "GUSTO", description: "ACH"))
    assert_not payee.matches?(line(-8, payee: "ACH", description: "GUSTO"))

    ref = @org.bank_rules.create!(name: "ref", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                   conditions_attributes: [ { field: "reference", operator: "equals", value: "INV-7" } ])
    l = line(-8); l.reference = "inv-7"
    assert ref.matches?(l)
  end

  test "a rule needs at least one condition, and operators must suit their field" do
    none = @org.bank_rules.build(name: "x", amount_sign: "any", action_kind: "Expense", account: @hosting)
    assert_not none.valid?
    assert_includes none.errors[:conditions].join, "at least one"

    bad = @org.bank_rules.build(name: "x", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                conditions_attributes: [ { field: "amount", operator: "contains", value: "5" } ])
    assert_not bad.valid?
    bad2 = @org.bank_rules.build(name: "x", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                 conditions_attributes: [ { field: "payee", operator: "more_than", value: "5" } ])
    assert_not bad2.valid?
    nan = @org.bank_rules.build(name: "x", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                conditions_attributes: [ { field: "amount", operator: "more_than", value: "lots" } ])
    assert_not nan.valid?
  end

  test "amounts may be typed with a currency sign or commas, and between must run low to high" do
    r = @org.bank_rules.create!(name: "big", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                conditions_attributes: [ { field: "amount", operator: "more_than", value: "$1,000.50" } ])
    assert_equal "1000.50", r.conditions.sole.value
    assert r.matches?(line(-1000.51))

    backwards = @org.bank_rules.build(name: "x", amount_sign: "any", action_kind: "Expense", account: @hosting, contact: @cf,
                                      conditions_attributes: [ { field: "amount", operator: "between", value: "20", value_to: "10" } ])
    assert_not backwards.valid?
    assert_includes backwards.errors.full_messages.join, "low to high"
  end

  test "the suggester and the import pass load every rule's conditions up front" do
    3.times { |i| conditioned(name: "r#{i}") }
    txn = line(-25, payee: "LYFT").tap(&:save!)
    suggester = Reconciliation::Suggester.new(@org, [ txn ], candidates: Reconciliation::Candidates.new(@org, [ txn ]))
    applier   = Reconciliation::ApplyRules.new(@org, [ txn ])
    [ suggester, applier ].each do |service|
      rules = service.instance_variable_get(:@rules)
      assert_equal 3, rules.size
      assert rules.all? { |r| r.association(:conditions).loaded? }, "#{service.class} loads conditions with the rules"
    end
  end

  test "pattern and match_kind still build the rule's first condition" do
    r = rule(match_kind: "starts_with", pattern: "sq *")
    assert_equal [ [ "text", "starts_with", "sq *" ] ], r.conditions.map { |c| [ c.field, c.operator, c.value ] }
  end

  test "the summary spells the conditions out" do
    assert_equal "payee or description contains “lyft” and amount more than 20.00", conditioned.when_summary
    assert_equal "payee or description contains “lyft” or amount more than 20.00", conditioned(match_all: false).when_summary
  end

  test "a rule that creates an expense or deposit names the contact" do
    assert_not @org.bank_rules.build(name: "x", pattern: "p", action_kind: "Expense", account: @hosting).valid?
    cf = @org.contacts.create!(name: "Cloudflare", kind: "vendor")
    assert @org.bank_rules.build(name: "x", pattern: "p", action_kind: "Expense", account: @hosting, contact: cf).valid?
    assert @org.bank_rules.build(name: "x", pattern: "p", action_kind: "Transfer", transfer_bank_account: @bank).valid?
  end

  test "apply! categorizes or transfers" do
    savings = create_bank_account(@org, name: "Savings", kind: "savings")
    l1 = line(-8, payee: "CLOUDFLARE").tap(&:save!)
    rule.apply!(l1)
    assert l1.reload.matched?
    assert_equal "Cloudflare", l1.document.contact.name
    l2 = line(-100, payee: "TRANSFER TO SAVINGS").tap(&:save!)
    rule(pattern: "savings", action_kind: "Transfer", account: nil, transfer_bank_account: savings).apply!(l2)
    assert l2.reload.document.transfer?
  end

  test "a rule can name the customer its costs are billed to, and what is said for one line wins" do
    northwind = @org.contacts.create!(name: "Northwind", kind: "customer")
    billed = rule(billable_to: northwind)
    assert_equal "Expense: Hosting · Cloudflare · bill to Northwind", billed.summary

    l1 = line(-8, payee: "CLOUDFLARE").tap(&:save!)
    billed.apply!(l1)
    assert_equal northwind, l1.reload.document.billable_to

    l2 = line(-9, payee: "CLOUDFLARE").tap(&:save!)
    billed.apply!(l2, billable_to: "Birch")
    assert_equal "Birch", l2.reload.document.billable_to.name

    l3 = line(-10, payee: "CLOUDFLARE").tap(&:save!)
    billed.apply!(l3, billable_to: "")
    assert_nil l3.reload.document.billable_to, "said to be for nobody, this once"

    refund = line(8, payee: "CLOUDFLARE").tap(&:save!)
    billed.apply!(refund)
    assert_nil refund.reload.document.billable_to, "money in is not a cost"
  end

  test "only an expense rule bills a customer, the customer is this organization's, and can't be deleted from under it" do
    northwind = @org.contacts.create!(name: "Northwind", kind: "customer")
    deposit = @org.bank_rules.build(name: "x", pattern: "p", action_kind: "Deposit", account: @hosting, contact: @cf, billable_to: northwind)
    assert_not deposit.valid?
    assert_includes deposit.errors[:billable_to].join, "expense"

    theirs = organizations(:two).contacts.create!(name: "Theirs", kind: "customer")
    assert_not @org.bank_rules.build(name: "x", pattern: "p", action_kind: "Expense", account: @hosting, contact: @cf, billable_to: theirs).valid?

    rule(billable_to: northwind)
    assert_not northwind.destroy
    assert Contact.exists?(northwind.id)
  end
end
