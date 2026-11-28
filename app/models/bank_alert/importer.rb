# frozen_string_literal: true

# Writes one parsed, account-matched BankAlert into the ledger. It reuses
# Account::ProviderImportAdapter so deduplication and the protection rules that
# apply to every provider import apply here too: a repeat alert or a
# user-edited transaction is not overwritten. Rules run once after the import
# (or once per batch from BankAlert::MailboxSync) so categories and merchants
# get assigned the same way as any other import.
class BankAlert::Importer
  def initialize(alert, apply_rules: true)
    @alert = alert
    @apply_rules = apply_rules
  end

  def call
    return alert unless alert.importable?

    entry = Account::ProviderImportAdapter.new(alert.account).import_transaction(
      external_id: "bank_alert_#{alert.external_id}",
      amount: alert.signed_amount,
      currency: alert.account.currency.presence || alert.currency.presence || "INR",
      date: alert.occurred_on,
      name: entry_name,
      source: "bank_alert",
      notes: alert.body.to_s.truncate(1000),
      extra: { "bank_alert" => extra_payload },
      replace_extra_namespaces: [ "bank_alert" ]
    )

    alert.update!(entry: entry, status: :imported, error: nil)
    ApplyRulesJob.perform_later(alert.family) if apply_rules
    alert
  rescue => error
    record_failure(error)
    alert
  end

  private
    attr_reader :alert, :apply_rules

    def entry_name
      name = alert.payee.presence || alert.display_name
      name.to_s[0, 120]
    end

    def extra_payload
      {
        "bank_key" => alert.bank_key,
        "channel" => alert.channel,
        "sender" => alert.sender,
        "reference" => alert.reference,
        "account_last4" => alert.account_last4,
        "received_at" => alert.received_at&.iso8601
      }.compact
    end

    def record_failure(error)
      alert.update!(status: :failed, error: "#{error.class}: #{error.message}".truncate(500))
      DebugLogEntry.capture(
        category: "bank_alerts",
        level: "error",
        message: "Could not import bank alert: #{error.message}",
        source: "BankAlert::Importer",
        family: alert.family,
        account: alert.account,
        provider_key: "bank_alert",
        metadata: { alert_id: alert.id, bank_key: alert.bank_key, external_id: alert.external_id }
      )
    rescue => nested
      Rails.logger.error("Bank alert import failure could not be recorded: #{nested.class}: #{nested.message}")
    end
end
