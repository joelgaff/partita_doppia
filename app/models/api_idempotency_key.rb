# What a write answered the first time it was asked under an `Idempotency-Key`,
# so a caller who never heard the answer can ask again without doing it twice.
# Kept a day; the fingerprint is the request, so the same key on a different
# request is refused rather than answered with something else's result.
class ApiIdempotencyKey < ApplicationRecord
  KEPT_FOR = 24.hours
  PENDING  = 0   # claimed, the work not finished

  belongs_to :api_token

  def pending? = status == PENDING

  def self.sweep = where(created_at: ...KEPT_FOR.ago).delete_all

  def self.fingerprint(request) = OpenSSL::Digest::SHA256.hexdigest([ request.method, request.path, request.raw_post ].join("\n"))
end
