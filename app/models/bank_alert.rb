# frozen_string_literal: true

# A single raw transaction alert received from an Indian bank, either by email
# (BankAlert::MailboxSync) or from a phone forwarding SMS to the relay endpoint.
# Parsing happens once on arrival; the parsed fields are stored so the page can
# show what was understood, and an unmatched or failed alert can be retried
# without the original message.
class BankAlert < ApplicationRecord
  belongs_to :family
  belongs_to :bank_alert_mailbox, optional: true
  belongs_to :account, optional: true
  belongs_to :entry, optional: true

  enum :status, {
    pending: "pending",
    imported: "imported",
    unmatched: "unmatched",
    failed: "failed",
    ignored: "ignored"
  }, default: :pending

  enum :direction, { debit: "debit", credit: "credit" }

  scope :recent, -> { order(received_at: :desc, created_at: :desc) }
  scope :needs_review, -> { where(status: %w[unmatched failed]) }

  validates :body, presence: true
  validates :external_id, presence: true, uniqueness: { scope: :family_id }

  def bank_name
    BankAlert::Parser.bank_name(bank_key)
  end

  # Entries store outflows as positive amounts and inflows as negative ones
  # (the same convention as Entry#classification), so a debit alert becomes a
  # positive entry and a credit alert a negative one.
  def signed_amount
    return nil if amount.blank?

    debit? ? amount : -amount
  end

  def importable?
    amount.present? && direction.present? && occurred_on.present? && account_id.present? && !ignored?
  end

  def display_name
    payee.presence || "#{bank_name} #{direction}".strip
  end

  # Alerts carry their own currency (an Indian alert is INR even when the
  # family's base currency is something else), so format from this rather than
  # from the family default.
  def amount_money
    return nil if amount.blank?

    Money.new(amount, currency.presence || "INR")
  end
end
