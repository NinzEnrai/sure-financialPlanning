# frozen_string_literal: true

# Receives a batch of bank SMS messages from the iPhone Shortcut. The token is
# a signed family id in the URL; it identifies the household without a browser
# session. Each message is parsed once and handed to the same ingestor used by
# the old relay path, so account mappings, rules and the review queue behave
# identically.
class BankAlertUploadsController < ActionController::API
  MAX_MESSAGES = 200

  before_action :ensure_sms_enabled

  def create
    family = Family.find_signed(params[:token], purpose: :bank_alert_upload)
    return render json: { error: "invalid upload token" }, status: :unauthorized unless family

    entries = Array(params[:messages]).first(MAX_MESSAGES)
    if entries.empty? && params[:body].present?
      entries = [ {
        body: params[:body],
        sender: params[:sender],
        received_at: params[:received_at]
      } ]
    end
    return render json: { error: "messages must be a non-empty list" }, status: :unprocessable_entity if entries.empty?

    counts = { received: entries.size, imported: 0, unmatched: 0, failed: 0 }

    entries.each do |entry|
      ingest(family, entry, counts)
    end

    render json: counts
  end

  private
    def ensure_sms_enabled
      head :not_found unless FeatureFlags.bank_alert_sms?
    end

    def ingest(family, entry, counts)
      attributes = if entry.respond_to?(:to_unsafe_h)
        entry.to_unsafe_h
      elsif entry.is_a?(Hash)
        entry.stringify_keys
      else
        { "body" => entry.to_s }
      end
      body = (attributes["body"] || attributes["text"]).to_s.strip
      if body.blank?
        counts[:failed] += 1
        return
      end

      sender = attributes["sender"].presence
      received_at = parse_received_at(attributes["received_at"])
      external_id = Digest::SHA256.hexdigest(
        [ family.id, sender, received_at.utc.iso8601, body ].join("\u0000")
      )

      alert = BankAlert::Ingestor.new(
        family: family,
        text: body,
        external_id: external_id,
        channel: "sms",
        sender: sender,
        received_at: received_at,
        apply_rules: true
      ).call

      case alert&.status
      when "imported" then counts[:imported] += 1
      when "unmatched" then counts[:unmatched] += 1
      else counts[:failed] += 1
      end
    rescue => error
      counts[:failed] += 1
      DebugLogEntry.capture(
        category: "bank_alerts",
        level: "error",
        message: "SMS upload message skipped: #{error.class}: #{error.message}".truncate(500),
        source: "BankAlertUploadsController",
        family: family,
        provider_key: "bank_alert",
        metadata: { error_class: error.class.name }
      )
    end

    def parse_received_at(value)
      return Time.current if value.blank?
      return Time.zone.at(value.to_i) if value.to_s.match?(/\A\d+\z/)

      Time.zone.parse(value.to_s) || Time.current
    rescue ArgumentError
      Time.current
    end
end
