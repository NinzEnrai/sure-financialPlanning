# frozen_string_literal: true

# Public, token-only endpoint for phone-side SMS forwarding. Android apps such
# as SMS to URL or MacroDroid POST the text of a bank SMS here; the token in the
# path identifies the family and is the only credential. It can append alerts
# for that family and nothing else.
#
# The endpoint is deliberately outside Api::V1: an API key grants read/write
# access to the whole ledger, which is too much to put on a phone that only
# needs to forward messages.
class BankAlertRelayController < ApplicationController
  skip_authentication
  skip_before_action :verify_authenticity_token

  MAX_TEXT_LENGTH = 10_000

  def create
    mailbox = BankAlertMailbox.includes(:family).find_by(ingest_token: params[:token].to_s)
    return render json: { error: "unknown_token" }, status: :not_found unless mailbox

    text = alert_text
    return render json: { error: "text_required" }, status: :unprocessable_entity if text.blank?

    alert = BankAlert::Ingestor.new(
      family: mailbox.family,
      text: text,
      external_id: external_id(text, mailbox),
      channel: "relay",
      sender: params[:sender].presence,
      received_at: received_at,
      apply_rules: true
    ).call

    render json: { received: true, status: alert.status, alert_id: alert.id }, status: :ok
  rescue ActionController::ParameterMissing
    render json: { error: "bad_request" }, status: :bad_request
  end

  private
    def alert_text
      candidate = [ params[:text], params[:message], params[:body], params[:sms] ].compact_blank.first
      candidate = request.raw_post if candidate.blank? && request.content_type.to_s.include?("text/plain")
      candidate.to_s.strip[0, MAX_TEXT_LENGTH]
    end

    # A forwarder may resend the same SMS on retry. Use the forwarder's own id
    # when it sends one; otherwise dedupe on text + sender + minute, which keeps
    # a retry from creating a second transaction without collapsing two genuine
    # identical payments made at different times.
    def external_id(text, mailbox)
      supplied = params[:id].presence || params[:message_id].presence
      return "relay:#{supplied}" if supplied.present?

      digest = Digest::SHA256.hexdigest(
        [ mailbox.id, text, params[:sender].to_s, received_at.utc.strftime("%Y%m%d%H%M") ].join("\u0000")
      )
      "relay:#{digest}"
    end

    def received_at
      value = params[:received_at].presence || params[:timestamp].presence
      return Time.current if value.blank?

      value.to_s.match?(/\A\d+\z/) ? Time.zone.at(value.to_i) : Time.zone.parse(value.to_s)
    rescue ArgumentError
      Time.current
    end
end
