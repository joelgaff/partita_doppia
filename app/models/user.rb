class User < ApplicationRecord
  include Auditable
  audited organization: ->(u) { u.organization }, label: ->(u) { u.email_address }, only: %w[name email_address]
  THEMES   = %w[dark light].freeze
  CODE_TTL = 10.minutes
  CODE_ATTEMPTS = 5          # wrong guesses before the code is void
  SEND_WINDOW   = 15.minutes # at most SENDS_PER_WINDOW codes per address in it
  SENDS_PER_WINDOW = 3

  belongs_to :organization
  has_many :api_tokens, dependent: :destroy

  normalizes :email_address, with: ->(e) { e.to_s.strip.downcase }

  validates :launchpad_public_id, uniqueness: true, allow_nil: true
  validates :email_address, presence: true
  validates :email_address, uniqueness: { case_sensitive: false, conditions: -> { where(launchpad_public_id: nil) } }, if: :local?
  validates :theme, inclusion: { in: THEMES }

  # email_address is synced display data from Launchpad, not an identifier.
  # `email` kept as an alias so existing views/callers keep working.
  alias_attribute :email, :email_address

  scope :local, -> { where(launchpad_public_id: nil) }

  def local? = launchpad_public_id.nil?

  # Whether the way sign-in works now (Auth.mode) is a way this person has.
  def may_sign_in? = Auth.launchpad? ? !local? : local?

  # The reconcile page's summary cards this person has tucked away.
  def hide_reconcile_card!(bank_account_id) = update!(hidden_reconcile_card_ids: (hidden_reconcile_card_ids + [ bank_account_id ]).uniq)
  def show_reconcile_card!(bank_account_id) = update!(hidden_reconcile_card_ids: hidden_reconcile_card_ids - [ bank_account_id ])
  def show_all_reconcile_cards!            = update!(hidden_reconcile_card_ids: [])

  # ── Magic-code sign-in (local mode), the rails-now way ─────────────────────

  # Generate a 6-digit code, store its digest, return the plaintext to email.
  # Raises when the address has asked too often; the caller shows the same
  # page either way so nothing leaks.
  # code: given only by development, to pin the code (see Auth.development_login_code).
  def issue_login_code!(code: nil)
    raise TooManyRequests if login_code_throttled?
    code  = code.presence || format("%06d", SecureRandom.random_number(1_000_000))
    sends = login_code_sent_at && login_code_sent_at > SEND_WINDOW.ago ? login_code_sends + 1 : 1
    update!(
      login_code_digest:     BCrypt::Password.create(code),
      login_code_expires_at: CODE_TTL.from_now,
      login_code_attempts:   0,
      login_code_sent_at:    Time.current,
      login_code_sends:      sends
    )
    code
  end

  # True once, for a live code; every wrong guess counts and the fifth voids it.
  def login_code_valid?(submitted)
    return false if login_code_digest.blank? || login_code_expires_at.blank? || login_code_expires_at.past?
    return false if login_code_attempts >= CODE_ATTEMPTS
    if BCrypt::Password.new(login_code_digest) == submitted.to_s.strip
      true
    else
      increment!(:login_code_attempts)
      false
    end
  end

  def clear_login_code!
    update!(login_code_digest: nil, login_code_expires_at: nil, login_code_attempts: 0)
  end

  def login_code_throttled?
    login_code_sent_at.present? && login_code_sent_at > SEND_WINDOW.ago && login_code_sends >= SENDS_PER_WINDOW
  end

  class TooManyRequests < StandardError; end

  # ── Changing the sign-in email: its own code, proven at the new address ──

  def issue_email_change_code!(new_email)
    raise TooManyRequests if login_code_throttled?
    code = format("%06d", SecureRandom.random_number(1_000_000))
    update!(pending_email_address: new_email, pending_email_code_digest: BCrypt::Password.create(code),
            pending_email_expires_at: CODE_TTL.from_now,
            login_code_sent_at: Time.current, login_code_sends: (login_code_sent_at && login_code_sent_at > SEND_WINDOW.ago ? login_code_sends + 1 : 1))
    code
  end

  def email_change_code_valid?(submitted)
    return false if pending_email_code_digest.blank? || pending_email_expires_at.blank? || pending_email_expires_at.past?
    BCrypt::Password.new(pending_email_code_digest) == submitted.to_s.strip
  end

  def cancel_email_change!
    update!(pending_email_address: nil, pending_email_code_digest: nil, pending_email_expires_at: nil)
  end
end
