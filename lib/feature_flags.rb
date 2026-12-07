# frozen_string_literal: true

module FeatureFlags
  class << self
    def db_sso_providers?
      auth_source = ENV["AUTH_PROVIDERS_SOURCE"]
      return auth_source.to_s.downcase == "db" if auth_source.present?

      # In production, prefer YAML by default so boot-time tasks (e.g. db:prepare)
      # do not attempt to query SSO provider tables before migrations run.
      return false if Rails.env.production?

      auth_source = Rails.configuration.app_mode.self_hosted? ? "db" : "yaml"

      auth_source.to_s.downcase == "db"
    end

    # Email bank-alert and statement ingestion is kept for a later fallback,
    # but SMS upload is the default path. Off unless explicitly enabled.
    def bank_alert_email?
      ActiveModel::Type::Boolean.new.cast(ENV.fetch("BANK_ALERTS_EMAIL_ENABLED", "true"))
    end

    def bank_alert_sms?
      ActiveModel::Type::Boolean.new.cast(ENV.fetch("BANK_ALERTS_SMS_ENABLED", "false"))
    end

    def intro_ui?
      Rails.configuration.x.ui.default_layout.to_s.in?(%w[intro dashboard])
    end
  end
end
