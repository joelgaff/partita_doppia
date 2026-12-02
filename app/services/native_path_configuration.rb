# What the native apps are told about our paths. The iOS app bundles a copy of
# this as its fallback (PartitaDoppia/Resources/path-configuration.json); keep
# the two in step.
module NativePathConfiguration
  MODAL_PATHS  = %w[/new$ /edit$ /copy$ /email$ /payments/new$].freeze
  PAGE_PATHS   = %w[/reports/budgets/\\d+/edit$].freeze   # end in /edit but are a page to work in: a budget's grid
  NATIVE_PATHS = { "/app/settings$" => "app_settings" }.freeze   # screens the app draws itself

  def self.ios_v1
    {
      settings: {},
      rules: [
        { patterns: [ ".*" ], properties: { context: "default", pull_to_refresh_enabled: true } },
        { patterns: MODAL_PATHS, properties: { context: "modal", pull_to_refresh_enabled: false } },
        { patterns: PAGE_PATHS, properties: { context: "default", pull_to_refresh_enabled: false } },   # later rules win
        *NATIVE_PATHS.map { |pattern, screen| { patterns: [ pattern ], properties: { view_controller: screen, pull_to_refresh_enabled: false } } }
      ]
    }
  end
end
