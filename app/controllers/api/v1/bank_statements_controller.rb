# Bringing a statement in: a file's text (CSV, OFX or QFX, read as the import
# page reads it) or lines already picked apart. Lines seen before are skipped,
# so the same statement can be sent twice.
class Api::V1::BankStatementsController < Api::V1::BaseController
  MAX_BYTES   = 5.megabytes
  MAX_LINES   = 5_000
  LINE_FIELDS = %i[date posted_on amount payee description reference external_id].freeze

  rescue_from(Imports::StatementUpload::NoAccount) { |e| render_error :bad_request, "invalid_parameter", "bank_account_id is required: #{e.message}" }
  rescue_from(Imports::OfxParser::ParseError)      { |e| render_error :unprocessable_entity, "invalid", e.message }

  def create
    given = fields(:bank_statement, :bank_account_id, :content, :filename, nested: { lines: LINE_FIELDS }, max_rows: MAX_LINES)
    bank  = Current.organization.bank_accounts.find(given[:bank_account_id]) if given[:bank_account_id].present?
    raise InvalidParameter, "Send lines or content: the statement's lines, or a file's text." if given[:lines].blank? && given[:content].blank?
    raise InvalidParameter, "The statement is too large; send at most #{MAX_BYTES / 1.megabyte} MB at a time." if given[:content].to_s.bytesize > MAX_BYTES

    @outcome = given[:lines].present? ? from_lines(given[:lines].map(&:to_h), bank) : Imports::StatementUpload.new(given[:content], organization: Current.organization, bank_account: bank, filename: given[:filename]).call
    return render_error(:unprocessable_entity, "invalid", @outcome.result.errors.to_sentence) if @outcome.result.imported.zero? && @outcome.result.duplicates.zero? && @outcome.result.errors.any?
    render :show, status: :created
  end

  private

  def from_lines(lines, bank)
    raise InvalidParameter, "bank_account_id is required with lines." unless bank
    rows = lines.map { |line| line.symbolize_keys.tap { |row| row[:posted_on] = Date.iso8601((row[:posted_on] || row.delete(:date)).to_s) } }
    Imports::StatementUpload::Outcome.new(result: Imports::BankStatementService.new(rows, bank_account: bank, organization: Current.organization).call, bank_account: bank)
  rescue Date::Error
    raise InvalidParameter, "Every line needs a date like 2026-05-01."
  end
end
