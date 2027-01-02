# frozen_string_literal: true

module Settings
  # Setup and review page for the Indian bank alerts importer. The page owns the
  # IMAP mailbox, the phone/SMS relay token, the bank-account mappings and the
  # list of recent alerts, including unmatched ones the owner can assign.
  class BankAlertsController < ApplicationController
    layout "settings"

    before_action :require_admin!
    before_action :require_preview_features!
    before_action :set_mailbox

    def show
      prepare_show_context
    end

    def update
      unless FeatureFlags.bank_alert_email?
        return redirect_to settings_bank_alerts_path,
                           alert: t(".email_disabled")
      end

      @mailbox.assign_attributes(mailbox_params)

      if @mailbox.save
        redirect_to settings_bank_alerts_path, notice: t(".saved")
      else
        prepare_show_context
        render :show, status: :unprocessable_entity
      end
    end

    def check_now
      unless FeatureFlags.bank_alert_email?
        return redirect_to settings_bank_alerts_path,
                           alert: t(".email_disabled")
      end

      unless @mailbox.configured?
        return redirect_to settings_bank_alerts_path, alert: t(".not_configured")
      end

      BankAlertMailboxSyncJob.perform_later(@mailbox.id)
      redirect_to settings_bank_alerts_path, notice: t(".started")
    end

    def assign_alert
      alert = Current.family.bank_alerts.find(params[:alert_id])
      account = Current.family.accounts.find(account_id_param)

      alert.update!(account: account)
      remember_mapping(alert, account)
      alert = BankAlert::Importer.new(alert).call

      if alert.imported?
        redirect_to settings_bank_alerts_path, notice: t(".imported")
      else
        redirect_to settings_bank_alerts_path, alert: t(".import_failed", error: alert.error.presence || t(".unknown_error"))
      end
    rescue ActiveRecord::RecordNotFound
      redirect_to settings_bank_alerts_path, alert: t(".missing")
    end

    # Re-runs parsing and import. Useful after the owner adds the mapping, or
    # after a parser update turns a failed alert into a usable one.
    def retry_alert
      alert = Current.family.bank_alerts.find(params[:alert_id])
      alert = BankAlert::Ingestor.new(
        family: Current.family,
        text: alert.body,
        external_id: alert.external_id,
        channel: alert.channel,
        sender: alert.sender,
        subject: alert.subject,
        received_at: alert.received_at,
        bank_alert_mailbox: alert.bank_alert_mailbox,
        account: alert.account
      ).call

      if alert.imported?
        redirect_to settings_bank_alerts_path, notice: t(".imported")
      elsif alert.unmatched?
        redirect_to settings_bank_alerts_path, alert: t(".still_unmatched")
      else
        redirect_to settings_bank_alerts_path, alert: t(".still_failed", error: alert.error.presence || t(".unknown_error"))
      end
    rescue ActiveRecord::RecordNotFound
      redirect_to settings_bank_alerts_path, alert: t(".missing")
    end

    def ignore_alert
      Current.family.bank_alerts.find(params[:alert_id]).update!(status: :ignored)
      redirect_to settings_bank_alerts_path, notice: t(".ignored")
    rescue ActiveRecord::RecordNotFound
      redirect_to settings_bank_alerts_path, alert: t(".missing")
    end

    def ignore_all_alerts
      ignored = Current.family.bank_alerts.needs_review.update_all(
        status: "ignored", updated_at: Time.current
      )
      redirect_to settings_bank_alerts_path, notice: t(".ignored_all", count: ignored)
    end

    def create_mapping
      mapping = Current.family.bank_alert_account_mappings.find_or_initialize_by(
        bank_key: mapping_params[:bank_key].presence || "unknown",
        account_last4: mapping_params[:account_last4].to_s.strip
      )
      mapping.account = Current.family.accounts.find(account_id_param)

      if mapping.save
        redirect_to settings_bank_alerts_path, notice: t(".mapping_saved")
      else
        redirect_to settings_bank_alerts_path, alert: mapping.errors.full_messages.to_sentence
      end
    rescue ActiveRecord::RecordNotFound
      redirect_to settings_bank_alerts_path, alert: t(".missing_account")
    end

    def destroy_mapping
      Current.family.bank_alert_account_mappings.find(params[:mapping_id]).destroy!
      redirect_to settings_bank_alerts_path, notice: t(".mapping_removed")
    rescue ActiveRecord::RecordNotFound
      redirect_to settings_bank_alerts_path, alert: t(".missing")
    end

    private
      def set_mailbox
        @mailbox = Current.family.bank_alert_mailbox || Current.family.build_bank_alert_mailbox
      end

      def prepare_show_context
        @email_enabled = FeatureFlags.bank_alert_email?
        @sms_enabled = FeatureFlags.bank_alert_sms?
        if @sms_enabled
          @sms_upload_url = bank_alert_upload_url(
            token: Current.family.signed_id(purpose: :bank_alert_upload),
            host: request.host_with_port,
            protocol: request.protocol
          )
          @sms_alerts = Current.family.bank_alerts.where(channel: "sms").recent.limit(20)
        end
        @alerts = Current.family.bank_alerts.includes(:account, :entry).recent.limit(30)
        @unmatched_alerts = Current.family.bank_alerts.unmatched.includes(:account).recent.limit(20)
        @failed_alerts = Current.family.bank_alerts.failed.recent.limit(20)
        @attention_count = Current.family.bank_alerts.needs_review.count
        @mappings = Current.family.bank_alert_account_mappings.includes(:account).order(:bank_key, :account_last4)
        @accounts = Current.family.accounts.visible.alphabetically
        @bank_options = BankAlert::Parser.bank_options
      end

      def account_id_param
        params[:account_id].presence ||
          params.dig(:bank_alert, :account_id) ||
          params.dig(:bank_alert_account_mapping, :account_id)
      end

      def mapping_params
        params.fetch(:bank_alert_account_mapping, {}).permit(:bank_key, :account_last4)
      end

      def mailbox_params
        permitted = params.require(:bank_alert_mailbox).permit(
          :email_address, :imap_host, :imap_port, :imap_username, :imap_password,
          :imap_folder, :use_ssl, :enabled
        )
        # A blank password field means "keep the saved one"; otherwise the form
        # would wipe the credential every time the owner edits the host.
        permitted.delete(:imap_password) if permitted[:imap_password].blank?
        permitted
      end

      def remember_mapping(alert, account)
        return if alert.account_last4.blank?

        mapping = Current.family.bank_alert_account_mappings.find_or_initialize_by(
          bank_key: alert.bank_key.presence || "unknown",
          account_last4: alert.account_last4
        )
        mapping.account = account
        mapping.save
      end
  end
end
