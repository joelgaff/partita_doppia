class SettingsController < ApplicationController
  def show
    @settings        = Current.organization.settings
    load_accounts
  end

  def update
    @settings = Current.organization.settings
    if @settings.update(settings_params)
      redirect_to settings_path, notice: "Settings updated."
    else
      load_accounts
      render :show, status: :unprocessable_entity
    end
  end

  # The entity whose books these are; shown in the sidebar, status bar, mail and PDFs.
  def organization
    if Current.organization.update(params.require(:organization).permit(:name))
      redirect_to settings_path, notice: "Books renamed to #{Current.organization.name}."
    else
      redirect_to settings_path, alert: "The name can't be blank."
    end
  end

  # The name mail goes out under and where replies land. The address itself is the operator's.
  def emailing
    save_settings(params.require(:organization_settings).permit(:email_from_name, :email_reply_to, :email_copy_to), what: "Email settings",
                  notice: ->(s) { "Email will go out as #{s.email_sender_name}#{s.email_reply_to ? ", replies to #{s.email_reply_to}" : ''}#{s.email_copy_to ? ", copies to #{s.email_copy_to}" : ''}." },
                  plain: { "Email reply to" => "reply-to", "Email copy to" => "the copy-to address" })
  end

  # Where payments are posted: printed on invoices as "make payments to … and send to …".
  def mailing
    save_settings(params.require(:organization_settings).permit(:mailing_address), what: "Mailing address",
                  notice: ->(s) { s.mailing_address ? "Invoices will say to send payments to #{s.mailing_address_lines.join(', ')}." : "Invoices will not carry a mailing address." })
  end

  # Invoice prefix and next number. A blank next number means "follow the invoices".
  def invoicing
    attrs = params.require(:organization_settings).permit(:invoice_prefix, :invoice_next_number)
    attrs[:invoice_next_number] = attrs[:invoice_next_number].presence
    save_settings(attrs, what: "Invoice numbering",
                  notice: ->(s) { "Invoices will be numbered from #{s.next_invoice_number}." },
                  plain: { "Invoice next number" => "the next number" })
  end

  # The revenue account a picked-up billable expense defaults to on an invoice. Blank: the expense's own.
  def billing
    attrs = params.require(:organization_settings).permit(:billable_income_account_id)
    save_settings(attrs, what: "Billable expenses",
                  notice: ->(s) { s.billable_income_account ? "Picked-up expenses will go to #{s.billable_income_account.name}." : "Picked-up expenses will go to each expense's own account." },
                  plain: { "Billable income account" => "the account" })
  end

  # The month the financial year ends in. Report presets follow it.
  def financial_year
    attrs = params.require(:organization_settings).permit(:financial_year_end_month)
    save_settings(attrs, what: "Financial year",
                  notice: ->(s) { "The financial year now starts on #{s.financial_year_start.strftime('%-d %B')}." },
                  plain: { "Financial year end month" => "the month" })
  end

  # Closing the books up to a date, or opening them again (see LockDate).
  def lock_date
    attrs = params.require(:organization_settings).permit(:lock_date)
    save_settings(attrs, what: "Lock date",
                  notice: ->(s) { s.lock_date ? "The books are locked up to #{s.lock_date.strftime('%b %-d, %Y')}." : "The books are no longer locked." })
  end

  # ── The "You" panel (local mode; Launchpad owns name and email otherwise) ──

  def profile
    return redirect_to settings_path, alert: "Your name comes from Launchpad." if Auth.launchpad?
    if Current.user.update(params.require(:user).permit(:name))
      redirect_to settings_path, notice: "Name saved."
    else
      redirect_to settings_path, alert: Current.user.errors.full_messages.to_sentence
    end
  end

  # A new address only takes over once a code sent to it comes back.
  def email
    return redirect_to settings_path, alert: "Your email comes from Launchpad." if Auth.launchpad?
    wanted = User.normalize_value_for(:email_address, params[:email])
    return redirect_to settings_path, alert: "That's already your email." if wanted == Current.user.email_address
    return redirect_to settings_path, alert: "That address is already in use." if User.local.where(email_address: wanted).where.not(id: Current.user.id).exists?
    code = Current.user.issue_email_change_code!(wanted)
    LoginMailer.code(Current.user, code, to: wanted).deliver_later
    redirect_to settings_path, notice: "A code is on its way to #{wanted}."
  rescue User::TooManyRequests
    redirect_to settings_path, alert: "Too many codes requested; try again in a few minutes."
  end

  def confirm_email
    user = Current.user
    return redirect_to settings_path if user.pending_email_address.blank?
    if user.email_change_code_valid?(params[:code])
      old = user.email_address
      user.update!(email_address: user.pending_email_address)
      user.cancel_email_change!
      LoginMailer.email_changed(user, old_address: old).deliver_later
      redirect_to settings_path, notice: "Email changed to #{user.email_address}."
    else
      redirect_to settings_path, alert: "That code isn't right or has expired."
    end
  end

  def cancel_email
    Current.user.cancel_email_change!
    redirect_to settings_path, notice: "Email change cancelled."
  end

  # Per-person, not per-organisation: the theme is saved on the user record
  # and follows them to any device. The page paints it before this returns.
  def appearance
    if Current.user.update(theme: params.require(:user)[:theme])
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to settings_path, notice: "Switched to the #{Current.user.theme} theme." }
      end
    else
      Current.user.reload
      redirect_to settings_path, alert: "That isn't one of the themes."
    end
  end

  private

  # One settings row saved: say what it now means, or why it was refused in plain words.
  def save_settings(attrs, what:, notice:, plain: {})
    settings = Current.organization.settings
    if settings.update(attrs)
      redirect_to settings_path, notice: notice.call(settings)
    else
      message = settings.errors.full_messages.to_sentence
      plain.each { |from, to| message = message.sub(from, to) }
      redirect_to settings_path, alert: "#{what} not saved: #{message}."
    end
  end

  def load_accounts
    @bank_accounts      = Current.organization.bank_accounts.active.ordered
    @asset_accounts     = Plutus::Asset.where(tenant: Current.organization).active.order(:code, :name)
    @liability_accounts = Plutus::Liability.where(tenant: Current.organization).active.order(:code, :name)
    @revenue_accounts   = Plutus::Revenue.where(tenant: Current.organization).active.order(:code, :name)
  end

  def settings_params
    params.require(:organization_settings).permit(:bank_account_id, :receivable_account_id, :payable_account_id)
  end
end
