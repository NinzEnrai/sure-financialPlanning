# frozen_string_literal: true

# Entry point for every bank alert channel: takes the raw text, parses it once,
# stores the alert, matches it to a Sure account through the saved bank/last-4
# mappings, and hands it to BankAlert::Importer.
#
# Alerts are idempotent on family + external_id, so an email re-read or a phone
# retry updates the existing row instead of creating a second transaction.
class BankAlert::Ingestor
  def initialize(family:, text:, external_id:, channel: "relay", sender: nil, subject: nil,
                 received_at: Time.current, bank_alert_mailbox: nil, account: nil, apply_rules: true)
    @family = family
    @text = text.to_s.strip
    @external_id = external_id.to_s
    @channel = channel
    @sender = sender
    @subject = subject
    @received_at = received_at || Time.current
    @bank_alert_mailbox = bank_alert_mailbox
    @account = account
    @apply_rules = apply_rules
    @redelivered = false
  end

  # True when call returned a previously imported alert without importing it
  # again, so batch pollers can tell a redelivery from a new import.
  def redelivered?
    @redelivered
  end

  def call
    @redelivered = false
    raise ArgumentError, "alert text is required" if text.blank?
    raise ArgumentError, "external_id is required" if external_id.blank?

    alert = family.bank_alerts.find_or_initialize_by(external_id: external_id)
    return alert if alert.persisted? && alert.ignored?
    if alert.persisted? && alert.imported?
      @redelivered = true
      return redeliver(alert)
    end

    alert.assign_attributes(
      channel: channel,
      sender: sender,
      subject: subject,
      body: text,
      received_at: received_at,
      bank_alert_mailbox: bank_alert_mailbox,
      account: account || alert.account
    )

    parsed = BankAlert::Parser.new(text, sender: sender, received_at: received_at).parse
    alert.assign_attributes(parsed.to_h)
    alert.status = :pending
    alert.error = nil
    alert.account ||= resolve_account(alert)

    if alert.account.nil?
      alert.status = :unmatched
      alert.save!
      return alert
    end

    alert.save!
    BankAlert::Importer.new(alert, apply_rules: apply_rules).call
  rescue BankAlert::Parser::UnparseableError => error
    alert&.update!(status: :failed, error: error.message)
    alert
  end

  private
    attr_reader :family, :text, :external_id, :channel, :sender, :subject, :received_at,
                :bank_alert_mailbox, :account, :apply_rules

    # A second copy of an already-imported alert still refreshes the raw text
    # (banks sometimes resend with more detail) but must not import again.
    def redeliver(alert)
      alert.update!(body: text, sender: sender, subject: subject, received_at: received_at) if text.present?
      alert
    end

    def resolve_account(alert)
      return nil if alert.account_last4.blank?

      mappings = family.bank_alert_account_mappings
      mapping = mappings.find_by(bank_key: alert.bank_key, account_last4: alert.account_last4)
      return mapping.account if mapping

      # A same-last-four mapping from another bank is only safe when it is the
      # sole candidate; otherwise the alert stays unmatched rather than booking
      # to the wrong account.
      fallback = mappings.where(account_last4: alert.account_last4).to_a
      fallback.one? ? fallback.first.account : nil
    end
end
