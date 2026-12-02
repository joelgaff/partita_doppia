module ApplicationHelper
  # 16px stroke glyphs for the sidebar, drawn in currentColor so the active/hover
  # states in CSS carry them. Keyed by nav destination, not by shape.
  NAV_ICONS = {
    dashboard: %(<path d="M2.5 13.5V9M8 13.5V3M13.5 13.5V6.5"/>),
    contacts:  %(<circle cx="8" cy="5.5" r="2.5"/><path d="M3 13.5c0-2.5 2.2-4 5-4s5 1.5 5 4"/>),
    invoices:  %(<path d="M3.5 2h9v12l-2.25-1.3L8 14l-2.25-1.3L3.5 14z"/><path d="M6 5.5h4M6 8.5h4"/>),
    bills:     %(<path d="M4 2.5h8v11l-1.5-1-1.5 1-1.5-1-1.5 1-1.5-1-1.5 1z"/><path d="M6.5 6h3M6.5 8.5h3"/>),
    expenses:  %(<path d="M2.5 4.5h11v7h-11z"/><path d="M2.5 7h11"/><path d="M10.5 9.5h1.5"/>),
    deposits:  %(<path d="M8 13.5v-8M5 8.5 8 5.5l3 3"/><path d="M2.5 13.5h11"/>),
    transfers: %(<path d="M2.5 5.5h9l-2.5-2.5M13.5 10.5h-9l2.5 2.5"/>),
    journal:   %(<path d="M4 2.5h8v11H4z"/><path d="M4 5h-1.5M4 8h-1.5M4 11h-1.5"/><path d="M6.5 6h3M6.5 9h3"/>),
    ledger:    %(<path d="M3 2.5h10v11H3z"/><path d="M8 2.5v11M5 5.5h1.5M5 8h1.5M9.5 5.5H11M9.5 8H11"/>),
    accounts:  %(<path d="M8 2 14 5.5H2z"/><path d="M4 7v4.5M8 7v4.5M12 7v4.5"/><path d="M2.5 13.5h11"/>),
    banking:   %(<rect x="2" y="4" width="12" height="8.5" rx="1.5"/><path d="M2 7h12"/><path d="M4.5 10.5h3"/>),
    reports:   %(<path d="M2.5 2.5v11h11"/><path d="M5 11 7.5 7.5l2.5 2 3-4.5"/>),
    reconcile: %(<path d="M2.5 5.5h8l-2-2M13.5 10.5h-8l2 2"/>),
    imports:   %(<path d="M8 2.5v7M5.5 7 8 9.5 10.5 7"/><path d="M2.5 11.5v2h11v-2"/>),
    tax:       %(<circle cx="5" cy="5" r="1.75"/><circle cx="11" cy="11" r="1.75"/><path d="M12.5 3.5 3.5 12.5"/>),
    more:      %(<circle cx="3.5" cy="8" r="1.2"/><circle cx="8" cy="8" r="1.2"/><circle cx="12.5" cy="8" r="1.2"/>),
    settings:  %(<path d="M2.5 5h11M2.5 11h11"/><circle cx="6" cy="5" r="1.75"/><circle cx="10.5" cy="11" r="1.75"/>)
  }.freeze

  def nav_icon(name)
    body = NAV_ICONS.fetch(name.to_sym)
    tag.svg(body.html_safe, viewBox: "0 0 16 16", fill: "none", stroke: "currentColor",
            "stroke-width": 1.4, "stroke-linecap": "round", "stroke-linejoin": "round",
            "aria-hidden": true)
  end

  # /invoices/:id, /bills/:id, ... for whichever type a document is.
  def document_path_for(document)
    public_send("#{document.documentable_name}_path", document)
  end

  def edit_document_path_for(document) = public_send("edit_#{document.documentable_name}_path", document)

  # Where a ledger entry's record lives: a document's page, or the document a
  # payment settled. Nil for entries with no record behind them.
  def entry_path_for(record)
    case record
    when Document then document_path_for(record)
    when Payment  then document_path_for(record.document)
    end
  end
  def void_document_path_for(document) = public_send("void_#{document.documentable_name}_path", document)
  def copy_document_path_for(document) = public_send("copy_#{document.documentable_name}_path", document)
  def approve_document_path_for(document) = public_send("approve_#{document.documentable_name}_path", document)
  def delete_document_path_for(document) = public_send("#{document.documentable_name}_path", document)
  def documents_path_for(document)     = public_send("#{document.documentable_name.pluralize}_path")

  # The data attributes a document form carries for the app: its submit's title moves to the navigation bar.
  def bridge_form_data(submit_title, **more)
    { controller: [ "bridge--form", more.delete(:controller) ].compact.join(" "), bridge_submit_title: submit_title, **more }
  end

  # The form target for a new or existing document of its type.
  def document_form_options(document)
    document.persisted? ? { url: document_path_for(document), method: :patch } : { url: documents_path_for(document), method: :post }
  end

  # "Void Invoice #12? This removes its ledger postings, 2 payments ($750.00) and returns 2 bank lines to unmatched."
  def void_confirm_message(document)
    c = document.void_consequences
    parts = [ "its ledger postings" ]
    parts << "#{pluralize(c[:payments], 'payment')} (#{money(c[:paid])})" if c[:payments].positive?
    parts << "returns #{pluralize(c[:bank_lines], 'bank line')} to unmatched" if c[:bank_lines].positive?
    "Void #{document.label}? This removes #{parts.to_sentence}."
  end

  # Active tracking categories with their options, loaded once per request for the line sheets.
  def tracking_categories
    @tracking_categories ||= Current.organization.tracking_categories.active.ordered.includes(:options).to_a
  end

  # One select per active category for a line; posts as <name>[tracking_option_ids][]
  def tracking_selects(object_name, line, style: "width:100%;", selected: nil)
    safe_join(tracking_categories.map do |category|
      current = line.respond_to?(:tracking_option_for) ? line.tracking_option_for(category)&.id : nil
      current = category.active_options.find { |o| Array(selected).include?(o.id) }&.id if selected
      select_tag "#{object_name}[tracking_option_ids][]",
                 options_for_select([ [ "— #{category.name} —", "" ] ] + category.active_options.map { |o| [ o.name, o.id ] }, current),
                 style: style, "aria-label": category.name
    end)
  end

  # The page's own name: the app's navigation bar shows it, the browser tab adds the app name.
  # A page may set it (content_for :title); otherwise it comes from what the page is about.
  def page_title
    content_for(:title).presence || derived_page_title
  end

  SECTION_TITLES = { "dashboard" => "Home", "bank_transactions" => "Reconcile", "journal_entries" => "Journal",
                     "menu" => "More", "bank_accounts" => "Banking", "sessions" => "Sign in", "setups" => "Set up",
                     "bank_feeds" => "Bank feed", "xero_connections" => "Xero",
                     "profit_and_losses" => "Profit and loss", "balance_sheets" => "Balance sheet", "trial_balances" => "Trial balance",
                     "general_ledgers" => "Account transactions", "accounts_receivable_agings" => "Receivables aging",
                     "accounts_payable_agings" => "Payables aging", "profit_and_loss_by_trackings" => "Profit and loss by tracking",
                     "general_ledger_summaries" => "General ledger summary", "account_summaries" => "Account summary",
                     "journal_reports" => "Journal report", "equity_summaries" => "Owner's equity summary",
                     "ledger_exceptions" => "General ledger exceptions", "budget_summaries" => "Budget summary",
                     "budget_variances" => "Budget variance",
                     "bank_summaries" => "Bank summary", "bank_reconciliations" => "Bank reconciliation",
                     "duplicate_statement_lines" => "Duplicate statement lines",
                     "cash_summaries" => "Cash summary", "cash_flow_statements" => "Cash flow statement", "cash_projections" => "Cash projection",
                     "document_registers" => "Register", "contact_activities" => "Contact activity", "contact_transactions" => "Contact transactions",
                     "income_expense_by_contacts" => "Income and expenses by contact", "billable_expenses_outstanding" => "Billable expenses outstanding",
                     "statements" => "Statement", "tracking_summaries" => "Tracking summary",
                     "history" => "History", "assurance" => "Assurance" }.freeze
  # What one of a section is called, where the plural's singular would mislead ("New journal").
  SECTION_NOUNS  = { "journal_entries" => "journal entry", "bank_transactions" => "bank line", "bank_accounts" => "bank account" }.freeze

  def derived_page_title
    section = SECTION_TITLES.fetch(controller_name, controller_name.humanize)
    noun    = SECTION_NOUNS.fetch(controller_name) { section.singularize.downcase }
    record  = [ @document, @contact, @bank_account, @bank_rule, @recurring_invoice, @tracking_category, @tax_rate ].compact.first
    label   = -> { record&.persisted? && (record.try(:label) || record.try(:name) || record.try(:display_name)) }   # only once a page is about a saved record
    case action_name
    when "index"         then section
    when "new", "create" then "New #{noun}"
    when "edit", "update" then label.call.presence&.then { |l| "Edit #{l}" } || "Edit #{noun}"
    else label.call.presence || section
    end
  end

  # Account and tracking chips on a reconcile card.
  def coding_chips(coding)
    return if coding.nil? || !coding.any?
    tag.span(class: "coding") do
      safe_join(coding.accounts.map { |a| tag.span(a, class: "coding-account") } +
                coding.tracking.map { |t| tag.span(t.name, class: "coding-tracking hue-#{t.color}") })
    end
  end

  # "Acme's Books", "Williams' Books".
  def possessive(name)
    name.to_s.end_with?("s") ? "#{name}'" : "#{name}'s"
  end

  # "Partita Doppia", never split or shortened.
  # The accounts a picker offers, plus the one this row already uses when it has
  # since been archived: an old document keeps its account through an edit.
  def with_chosen_account(accounts, chosen)
    chosen.nil? || accounts.include?(chosen) ? accounts : accounts.to_a + [ chosen ]
  end

  def app_name = Rails.application.config.x.app_name

  def money(amount)
    "$#{number_with_precision(amount, precision: 2, delimiter: ',')}"
  end

  # +$1,000.00 / -$8.00 for statement lines.
  def signed_money(amount)
    "#{amount.negative? ? '-' : '+'}#{money(amount.abs)}"
  end

  def status_badge(status)
    tag.span(status, class: "badge badge-#{status}")
  end

  # Sidebar entry: icon + label, marked active when the current controller is one
  # of the sections it covers.
  # `except` names sections under it that have an entry of their own.
  def nav_item(label, path, icon:, sections: nil, except: nil)
    active = nav_active?(sections || icon) && !nav_active?(except)
    link_to(path, class: ("active" if active), "aria-current": ("page" if active), title: label) do
      safe_join([ nav_icon(icon), tag.span(label) ])
    end
  end

  # The phone's bottom bar. Four sections get a tab of their own; everything
  # else lives behind More, which is marked current when none of the four is.
  TAB_SECTIONS = {
    dashboard: %w[dashboard],
    invoices:  %w[invoices recurring_invoices],
    expenses:  %w[expenses],
    reconcile: %w[bank_transactions bank_rules]
  }.freeze

  def tab_item(label, path, icon:)
    active = nav_active?(TAB_SECTIONS.fetch(icon))
    link_to(path, class: ("active" if active), "aria-current": ("page" if active)) do
      safe_join([ nav_icon(icon), tag.span(label) ])
    end
  end

  def more_tab_active? = TAB_SECTIONS.values.flatten.none? { |s| nav_active?(s) }

  # One link in a row of chips; the current one is marked for CSS and for screen readers.
  def chip_link(label, path, active:)
    link_to label, path, class: ("active" if active), "aria-current": ("page" if active)
  end

  def nav_active?(sections)
    Array(sections).any? { |s| controller_path == s.to_s || controller_path.start_with?("#{s}/") }
  end
end
