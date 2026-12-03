Rails.application.routes.draw do
  root "dashboard#index"

  # The iOS app: what its More tab shows, and which paths it opens as modals.
  get "menu", to: "menu#show"
  get "configurations/ios_v1", to: "configurations#ios_v1", defaults: { format: :json }

  # Built-in sign-in (local mode); in Launchpad mode these hand over to the hub.
  resource :session, only: %i[new create destroy] do
    get  :verify
    post :confirm
  end
  resource :setup, only: %i[new create]

  # Auth lives entirely at the Launchpad hub (see LaunchpadAuthentication).
  resources :invoices, only: %i[index show new create edit update destroy] do
    member do
      get  :print
      get  :email
      post :send_email
      post :void
      post :approve
      post :mark_sent
      post :mark_unsent
      get  :copy
    end
    resource :share, only: %i[create update destroy], module: :invoices   # the public link: make, roll, stop
  end
  resources :bills, only: %i[index show new create edit update destroy] do
    member { post :void; post :approve; get :copy }
  end
  %i[expenses deposits transfers].each do |kind|
    resources kind, only: %i[index show new create edit update destroy] do
      member { post :void }
    end
  end
  resources :documents, only: [] do
    resources :payments, only: %i[new create]
    resources :notes,    only: :create, controller: "document_notes"
  end
  resources :payments, only: :destroy
  namespace :accounts do
    resource :billing_income, only: :update   # pair the ticked expense accounts with an income account
  end
  resources :accounts, only: %i[index new create edit update] do
    member { post :archive; post :restore }
  end
  resource :recoding, only: %i[new create]
  get "reclassification/new", to: redirect { |_, request| "/recoding/new#{"?#{request.query_string}" if request.query_string.present?}" }   # its name until it did more
  resources :bank_accounts, except: :destroy do
    member do
      post :archive
      post :restore
    end
  end
  resources :contacts do
    resources :billable_expenses, only: :index, module: :contacts   # the costs an invoice for them can pick up
  end
  resources :journal_entries, only: %i[index show new create edit update destroy] do
    member { post :void }
  end
  resources :recurring_invoices do
    member { post :run_now }
  end
  resources :bank_transactions, only: %i[index] do
    collection { patch :card_visibility }
    member do
      post :match
      post :allocate
      post :categorize
      post :transfer
      post :accept_suggestion
      post :ignore
      post :unmatch
    end
  end
  resources :bank_rules, except: :show
  resource  :contact_import,           only: %i[new create]
  resource  :chart_of_accounts_import, only: %i[new create]

  # Xero-migration landing page + per-format Xero importers.
  # /imports              → index (landing page listing each importer)
  # /imports/invoices/new → Xero sales invoices CSV
  # /imports/bills/new    → Xero bills (purchases) CSV
  # /imports/bank/new     → bank statement CSV (both plain and Xero shape)
  # /imports/journals/new → Xero Journal report (full ledger history)
  # /imports/tax_rates/new → tax rates CSV
  resources :imports, only: :index
  namespace :imports do
    resource :invoices, only: %i[new create]
    resource :bills,    only: %i[new create]
    resource :bank,     only: %i[new create], controller: "bank"
    resource :journals, only: %i[new create]
    resource :tax_rates, only: %i[new create]
  end

  resource :settings, only: %i[show update] do
    patch :invoicing
    patch :billing
    patch :financial_year
    patch :lock_date
    patch :emailing
    patch :mailing
    patch :appearance
    patch :organization
    patch :profile
    patch :email
    patch :confirm_email
    patch :cancel_email
  end
  resources :people, only: %i[index create destroy], path: "settings/people"
  resources :api_tokens, only: %i[index create destroy], path: "settings/api_tokens"
  resources :tracking_categories, except: :show, path: "settings/tracking_categories"
  resource  :bank_feed, only: %i[show create update destroy], path: "settings/bank_feed" do
    post :sync
    post :backfill
  end
  resource :xero_connection, only: %i[show update destroy], path: "settings/xero" do
    post :connect
    get  :callback
    get  :progress
  end
  resources :tax_rates, path: "settings/tax_rates"

  # The JSON API (docs/API_PLAN.md): a bearer token, one organization per token.
  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      resource :me, only: :show, controller: "me"
      resource :organization, only: :show
      resources :contacts, :tax_rates, :tracking_categories, only: %i[index show create update destroy]
      resources :accounts, :bank_accounts, only: %i[index show create update]   # archived, never removed
      resources :invoices, :bills, :expenses, :deposits, :transfers, :journal_entries, only: %i[index show create update destroy] do
        member do
          post :approve   # a draft becomes real
          post :void      # undone, and kept for the record
        end
      end
      resources :invoices, only: [] do
        member do
          post :send_email    # to the customer, PDF attached
          post :mark_sent     # sent some other way
          post :mark_unsent
        end
      end
      resources :statements, only: :create   # email a customer their statement
      resources :recodings, only: %i[index create]   # find lines on an account; move them or flag them billable
      resources :payments, only: %i[index show create destroy]
      resources :bank_statements, only: :create   # bring a statement in: a file's text, or lines
      resources :bank_transactions, only: %i[index show] do
        member do   # reconciling a line
          get  :suggestions
          post :accept_suggestion
          post :match
          post :allocate
          post :categorize
          post :transfer
          post :ignore
          post :unmatch
        end
      end
      resources :bank_rules, only: %i[index show create update destroy] do
        post :apply, on: :collection   # run the rules over every line still waiting
      end
      resources :recurring_invoices, only: %i[index show create update destroy] do
        post :run, on: :member   # make its invoice now
      end
      get "reconciliation", to: "reconciliations#show"
      get "history",        to: "history#index"
      resources :budgets, only: %i[index show create update destroy]
      resources :saved_reports, only: %i[index show] do
        get :report, on: :member, to: "reports#show"
      end
      get "reports",                 to: "reports#index"
      get "reports/cash_projection", to: "cash_projections#show"
      get "reports/:key",            to: "reports#show"
      match "*path", to: "base#not_found", via: :all   # keep last: anything below it is never reached
    end
  end

  get "history"   => "history#index",  as: :history     # the organisation's audit log
  get "assurance" => "assurance#show", as: :assurance   # what the log says is worth a second look
  get "reports" => "reports#index", as: :reports
  namespace :reports do
    resource :profit_and_loss,             only: :show
    resource :profit_and_loss_by_tracking, only: :show
    resource :tracking_summary,            only: :show
    resource :balance_sheet,               only: :show
    resource :trial_balance,               only: :show
    resource :general_ledger,              only: :show                    # Account transactions; the address is the old name
    get "account_transactions", to: "general_ledgers#show"
    resource :general_ledger_summary,      only: :show
    resource :account_summary,             only: :show
    resource :journal_report,              only: :show
    resource :equity_summary,              only: :show
    resource :ledger_exceptions,           only: :show, controller: "ledger_exceptions"
    resource :accounts_receivable_aging,   only: :show
    resource :accounts_payable_aging,      only: :show
    resource :invoice_register,            only: :show
    resource :bill_register,               only: :show
    resource :customer_activity,           only: :show
    resource :supplier_activity,           only: :show
    resource :contact_transactions,        only: :show, controller: "contact_transactions"
    resource :income_expense_by_contact,   only: :show, controller: "income_expense_by_contacts"
    resource :billable_expenses_outstanding, only: :show, controller: "billable_expenses_outstanding"
    resource :statement,                   only: :show do                 # a customer's statement: page, PDF, and emailing it
      post :deliver
    end
    resource :cash_summary,                only: :show
    resource :cash_flow_statement,         only: :show
    resource :cash_projection,             only: :show
    resource :bank_summary,                only: :show
    resource :bank_reconciliation,         only: :show
    resource :duplicate_statement_lines,   only: :show, controller: "duplicate_statement_lines"
    resource :budget_summary,              only: :show
    resource :budget_variance,             only: :show
    resources :saved_reports, only: %i[create show edit update destroy]   # Save as: a report kept with its settings
    resources :budgets do                                                 # the Budget Manager; show.csv is the export
      resource :import, only: :create, module: :budgets                   # a Xero Budget Manager export, uploaded
    end
  end

  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # A share link: the invoice and its PDF for whoever holds the token, no sign-in.
  get "i/:token", to: "public/invoices#show", as: :public_invoice, constraints: { format: /pdf/ }

  get "up" => "rails/health#show", as: :rails_health_check
end
