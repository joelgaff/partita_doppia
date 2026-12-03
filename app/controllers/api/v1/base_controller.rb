# Every API controller's parent: a bearer token instead of a browser session,
# JSON whatever was asked for, and one shape for every error.
class Api::V1::BaseController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  # A parameter that was sent but can't be read. Refused, so a caller never
  # mistakes an unfiltered list for a filtered one.
  class InvalidParameter < StandardError; end

  PER_PAGE, MAX_PER_PAGE, MAX_PAGE = 50, 200, 1_000_000
  LIST_PARAMS = %w[tracking_option_ids account_ids bank_account_ids].freeze   # the only parameters that take several values
  MAX_ROWS    = 500                                # lines on one document, conditions on one rule: more is not a real one
  DATE_FIELD  = /\A(date|.+_date|.+_on)\z/         # a field that holds a day
  SCALARS     = [ String, Numeric, TrueClass, FalseClass, NilClass ].freeze
  helper ApiHelper

  before_action { request.format = :json }
  rate_limit to: 300, within: 1.minute, scope: "api", with: -> { render_error :too_many_requests, "rate_limited", "Too many requests; wait a minute." }
  before_action :authenticate, :require_write_scope, :one_value_each
  around_action :answer_once, if: -> { request.post? && request.headers["Idempotency-Key"].present? }

  rescue_from ActiveRecord::RecordNotFound do
    render_error :not_found, "not_found", "No such record."
  end
  rescue_from(InvalidParameter) { |e| render_error :bad_request, "invalid_parameter", e.message }
  rescue_from(ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed) { |e| render_invalid e.record }
  rescue_from(ActiveRecord::InvalidForeignKey) { render_error :unprocessable_entity, "invalid", "It is in use elsewhere in the books and can't be removed." }
  rescue_from(ActionDispatch::Http::Parameters::ParseError) { render_error :bad_request, "invalid_parameter", "The body must be JSON." }

  wrap_parameters false   # the body is read as sent (see `fields`), so an unknown field can be refused

  def not_found = render_error(:not_found, "not_found", "No such address.")

  private

  def authenticate
    token = authenticate_with_http_token { |plaintext, _options| ApiToken.authenticate(plaintext) }
    return unauthorized unless token
    Current.api_token    = token
    Current.user         = token.user
    Current.organization = token.user.organization
  end

  def unauthorized
    response.headers["WWW-Authenticate"] = %(Bearer realm="API")
    render_error :unauthorized, "unauthorized", "Send an API token: Authorization: Bearer <token>. Tokens are made under Settings."
  end

  # Anything but a read needs a token made for writing. This goes by the verb,
  # so nothing with an effect (a sync, an email) may ever answer to GET.
  def require_write_scope
    return if request.get? || request.head? || Current.api_token.write?
    render_error :forbidden, "forbidden", "This token is read-only."
  end

  # A POST sent with an `Idempotency-Key` is done once: asked again, it gets the
  # first answer back. Only a success is remembered, so a refused request can be
  # mended and sent again under the same key.
  def answer_once
    key, fingerprint = request.headers["Idempotency-Key"].to_s.first(255), ApiIdempotencyKey.fingerprint(request)
    keys = Current.api_token.idempotency_keys
    # The key is claimed before the work is done, so the same request arriving twice at once is done once.
    claim = begin
      keys.create!(key: key, fingerprint: fingerprint, status: ApiIdempotencyKey::PENDING, body: "")
    rescue ActiveRecord::RecordNotUnique
      nil
    end
    return answer_again(keys.find_by!(key: key), fingerprint) unless claim

    done = false
    begin
      yield
      done = response.successful?
    ensure
      if done
        claim.update_columns(status: response.status, body: response.body, location: response.headers["Location"])
      else
        claim.delete   # refused or failed: the key is free for the mended request
      end
    end
  end

  def answer_again(seen, fingerprint)
    return render_error(:unprocessable_entity, "idempotency_key_reused", "This Idempotency-Key was used for a different request.") if seen.fingerprint != fingerprint && !seen.pending?
    return render_error(:conflict, "idempotency_in_progress", "A request under this Idempotency-Key is still being done; ask again shortly.") if seen.pending?
    response.headers["Idempotent-Replayed"] = "true"
    response.headers["Location"] = seen.location if seen.location
    render json: seen.body, status: seen.status
  end

  # `page[]=1` or `number[a]=1` where one value is meant would break whatever
  # reads it; refuse it here, once, for every address.
  def one_value_each
    request.query_parameters.each do |name, value|
      next if value.is_a?(String) || (LIST_PARAMS.include?(name) && value.is_a?(Array) && value.all?(String))
      raise InvalidParameter, "#{name} takes #{LIST_PARAMS.include?(name) ? 'a list of values' : 'one value'}."
    end
  end

  # One page of a list. The headers say how many records there are in all and
  # where the pages either side are, filters kept.
  def paginate(scope)
    page     = [ params[:page].to_i, 1 ].max
    raise InvalidParameter, "page must be no more than #{MAX_PAGE}." if page > MAX_PAGE
    per_page = (params[:per_page].presence || PER_PAGE).to_i.clamp(1, MAX_PER_PAGE)
    total    = scope.count
    links = { "prev" => (page - 1 if page > 1), "next" => (page + 1 if page * per_page < total) }.compact.map do |rel, number|
      %(<#{url_for(request.query_parameters.merge(page: number, per_page: per_page, only_path: false))}>; rel="#{rel}")
    end
    response.headers["X-Total-Count"] = total.to_s
    response.headers["Link"] = links.join(", ") if links.any?
    scope.offset((page - 1) * per_page).limit(per_page)
  end

  # Narrowed to what changed at or after `updated_since` (ISO 8601), when sent.
  def updated_since(scope)
    return scope if params[:updated_since].blank?
    scope.where(scope.klass.arel_table[:updated_at].gteq(Time.iso8601(params[:updated_since].to_s)))
  rescue ArgumentError
    raise InvalidParameter, "updated_since must be a time like 2026-05-01T00:00:00Z."
  end

  # `from` and `to` as dates (YYYY-MM-DD), each nil when not sent.
  def date_params
    %i[from to].map do |name|
      next if params[name].blank?
      Date.iso8601(params[name].to_s)
    rescue Date::Error
      raise InvalidParameter, "#{name} must be a date like 2026-05-01."
    end
  end

  # Narrowed to a date column from `from` to `to`, either or both.
  def between_dates(scope, column)
    from, to = date_params
    scope = scope.where(column => from..) if from
    scope = scope.where(column => ..to)   if to
    scope
  end

  # A parameter that takes one of a few values: the value, nil when not sent.
  def choice(name, allowed)
    value = params[name].presence or return nil
    allowed.include?(value) ? value : raise(InvalidParameter, "#{name} must be one of: #{allowed.join(', ')}.")
  end

  # archived=true is only the archived, archived=false only the rest; unsent, both.
  def by_archived(scope)
    case choice(:archived, %w[true false])
    when "true"  then scope.archived
    when "false" then scope.active
    else scope
    end
  end

  # The body of a write: the record's fields, bare or under its name. Only the
  # named fields are taken; any other is refused, so a misspelt one is never
  # quietly dropped. `nested` names fields that hold a record or a list of them.
  def fields(key, *permitted, nested: {}, allow_empty: false, max_rows: MAX_ROWS, either: [])
    body  = request.request_parameters
    given = body[key.to_s].is_a?(Hash) ? body[key.to_s] : body
    raise InvalidParameter, "Send the #{key.to_s.humanize.downcase}'s fields as JSON." if given.empty? && !allow_empty
    unknown = given.keys - names_of(permitted) - nested.keys.map(&:to_s) - either.map(&:to_s)   # `either` takes one value or a list; its reader checks it
    raise InvalidParameter, "Unknown #{'field'.pluralize(unknown.size)}: #{unknown.join(', ')}." if unknown.any?
    well_formed!(given.except(*nested.keys.map(&:to_s), *either.map(&:to_s)), permitted)
    nested.each do |list, allowed|
      next unless given.key?(list.to_s)
      rows = given[list.to_s]
      rows = [ rows ] if rows.is_a?(Hash)   # one record, where the field holds one
      raise InvalidParameter, "#{list} must be a list of records." unless rows.is_a?(Array) && rows.all?(Hash)
      raise InvalidParameter, "#{list} takes at most #{max_rows} at a time." if rows.size > max_rows
      unknown = rows.flat_map(&:keys).uniq - names_of(allowed)
      raise InvalidParameter, "Unknown #{'field'.pluralize(unknown.size)} in #{list}: #{unknown.join(', ')}." if unknown.any?
      rows.each { |row| well_formed!(row, allowed, within: list) }
    end
    ActionController::Parameters.new(given).permit(*permitted, **nested)
  end

  def names_of(permitted) = permitted.flat_map { |name| name.is_a?(Hash) ? name.keys : name }.map(&:to_s)

  # A field holds one value, or a list of them where it is declared as one ({ tracking_option_ids: [] });
  # a day is a real day. Anything else is refused: `permit` would quietly drop it, and the model would
  # quietly turn a date it can't read into today.
  def well_formed!(given, permitted, within: nil)
    lists = permitted.grep(Hash).flat_map(&:keys).map(&:to_s)
    where = within ? " in #{within}" : ""
    given.each do |name, value|
      if lists.include?(name)
        raise InvalidParameter, "#{name}#{where} must be a list of values." unless value.nil? || (value.is_a?(Array) && value.all? { |item| SCALARS.any? { |type| item.is_a?(type) } })
      elsif SCALARS.none? { |type| value.is_a?(type) }
        raise InvalidParameter, "#{name}#{where} takes one value."
      elsif name.match?(DATE_FIELD) && value.present?
        (Date.iso8601(value.to_s) rescue raise(InvalidParameter, "#{name}#{where} must be a date like 2026-05-01."))
      end
    end
  end

  # An amount a caller sent, when the code it goes to would choke on what isn't one.
  def amount!(value, name)
    return nil if value.blank?
    MoneyText.parse(value.to_s) or raise InvalidParameter, "#{name} must be an amount like 250.00."
  end

  # One or several email addresses, as a list or a comma-separated string; a bad one is a 422.
  def addresses(value, name)
    list = (value.is_a?(Array) ? value : value.to_s.split(/[,;\s]+/)).map { |address| address.to_s.strip }.compact_blank.uniq(&:downcase)
    raise InvalidParameter, "#{name} is required: an email address, or several." if list.empty?
    bad = list.grep_v(URI::MailTo::EMAIL_REGEXP)
    problem = if list.size > MAX_RECIPIENTS then "#{name} takes at most #{MAX_RECIPIENTS} addresses"
    elsif bad.any? then "#{bad.first(3).to_sentence} #{bad.one? ? "isn't an email address" : "aren't email addresses"}"
    end
    return list unless problem
    render_error :unprocessable_entity, "invalid", "#{problem}."
    nil
  end

  MAX_RECIPIENTS = 10

  # Email leaves the building: an hour's worth is capped for each person (not each token: a person can
  # make more tokens), apart from the API's own limit.
  def self.slows_sending(only:)
    rate_limit to: 30, within: 1.hour, scope: "api-sending", by: -> { Current.user&.id || request.remote_ip }, only: only,
               with: -> { render_error :too_many_requests, "rate_limited", "That is a lot of email in an hour. Try again later." }
  end

  # Tracking options may only be this organization's: the models look one up by id alone.
  def own_tracking!(ids)
    ids  = Array(ids).flatten.compact_blank.map(&:to_i).uniq
    ours = TrackingOption.joins(:tracking_category).where(tracking_categories: { organization_id: Current.organization.id }, id: ids).count
    raise ActiveRecord::RecordNotFound if ours != ids.size
  end

  # `archived: true` archives and `false` restores; anything else leaves it be.
  def archive_or_restore(record, archived)
    return if archived.nil?
    wanted = ActiveModel::Type::Boolean.new.cast(archived)
    wanted ? record.archive! : record.restore! unless record.archived? == wanted
  end

  def render_created(record, location)
    response.headers["Location"] = location
    render :show, status: :created
  end

  # What the model, or a rule of the books, refuses: 422 with the reason and the fields at fault.
  def render_invalid(record, message = nil)
    message ||= record.errors.full_messages.to_sentence.presence || "It could not be saved"
    message = "#{record.label} #{message}" if message.match?(/\A[a-z]/) && record.respond_to?(:label)   # "is in a locked period" needs its subject
    render_error :unprocessable_entity, "invalid", "#{message.delete_suffix('.')}.", fields: record.errors.to_hash.presence
  end

  def render_error(status, code, message, fields: nil)
    render json: { error: { code: code, message: message, fields: fields }.compact }, status: status
  end
end
