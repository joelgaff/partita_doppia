# Be sure to restart your server when you modify this file.

# What a page may load and do. Scripts come from this app only, and only the
# ones the page names with its nonce (the import map and its modules); nothing
# is embedded and the app is framed by nobody.
#
# Three things are looser than they might be, each for a reason:
# - Styles allow inline: the views carry `style` attributes throughout, which
#   a nonce cannot cover. Scripts are the risk a policy is for.
# - One inline handler is allowed by its hash: `window.print()` on the Print
#   buttons. The public invoice page loads no scripts at all, so its button
#   cannot be a Stimulus action. A test holds the views to that one handler.
# - Forms may post to the sign-in hub: that is where Sign out goes.
Rails.application.configure do
  print_button = "'sha256-#{Base64.strict_encode64(Digest::SHA256.digest('window.print()'))}'"

  config.content_security_policy do |policy|
    policy.default_src     :self
    policy.script_src      :self, "'unsafe-hashes'", print_button
    policy.style_src       :self, :unsafe_inline, "https://fonts.googleapis.com"
    policy.font_src        :self, :data, "https://fonts.gstatic.com"
    policy.img_src         :self, :data, :blob, :https     # attachments may be served from object storage
    policy.connect_src     :self
    policy.object_src      :none
    policy.base_uri        :self
    policy.frame_ancestors :none
    policy.form_action     :self, -> { Auth.launchpad_base_url.presence || "'self'" }
  end

  # A fresh nonce a response; Turbo reads it from the csp-nonce meta tag.
  config.content_security_policy_nonce_generator  = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
  config.content_security_policy_nonce_auto       = true

  # In development the error pages' console is inline script: report there, enforce everywhere else.
  config.content_security_policy_report_only = Rails.env.development?
end
