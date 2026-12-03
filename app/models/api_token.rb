# A key to the API (`/api/v1`), acting as the person who made it. The token is
# shown once, when it is issued; only its digest is kept, so it can be checked
# but never read back. Revoking keeps the row, so the history still names it.
class ApiToken < ApplicationRecord
  include Auditable
  audited organization: ->(t) { t.user.organization }, label: ->(t) { t.name }, only: %w[name scope revoked_at]

  SCOPES = %w[read write].freeze
  PREFIX = "pd_".freeze
  USED_EVERY = 1.minute   # how often a token in steady use writes down that it was used

  belongs_to :user
  has_one :organization, through: :user
  has_many :idempotency_keys, class_name: "ApiIdempotencyKey", dependent: :delete_all

  attr_reader :plaintext   # set by issue!, gone on the next load

  validates :name, presence: true, length: { maximum: 80 }
  validates :scope, inclusion: { in: SCOPES }

  scope :live, -> { where(revoked_at: nil) }

  def self.issue!(user:, name:, scope: "read")
    plaintext = PREFIX + SecureRandom.alphanumeric(40)
    create!(user: user, name: name.to_s.strip, scope: scope, token_digest: digest(plaintext), last_four: plaintext.last(4)).tap do |token|
      token.instance_variable_set(:@plaintext, plaintext)
    end
  end

  # The live token this plaintext belongs to, or nil. A token is no better
  # than its person: someone who couldn't sign in to the pages can't use one.
  def self.authenticate(plaintext)
    return nil if plaintext.blank?
    token = live.find_by(token_digest: digest(plaintext))
    token&.tap(&:used!) if token&.user&.may_sign_in?
  end

  def self.digest(plaintext) = OpenSSL::Digest::SHA256.hexdigest(plaintext.to_s)

  def write?   = scope == "write"
  def revoked? = revoked_at.present?
  def revoke!  = update!(revoked_at: Time.current)

  def used!
    update_column(:last_used_at, Time.current) if last_used_at.nil? || last_used_at < USED_EVERY.ago
  end
end
