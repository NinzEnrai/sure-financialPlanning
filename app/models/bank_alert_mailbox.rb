# frozen_string_literal: true

# One inbox per family for Indian bank emails: transaction alerts and monthly
# e-statement PDF attachments. The app polls it over IMAP (Gmail app password or
# any IMAP provider). Alerts are parsed into transactions; PDFs are saved as
# normal statements and sent through the AI import pipeline for review.
class BankAlertMailbox < ApplicationRecord
  include Encryptable

  belongs_to :family
  has_many :bank_alerts, dependent: :destroy

  # IMAP passwords are app passwords (Gmail, Fastmail, etc.) and a statement PDF
  # password is also a secret. Encryption is optional in development, matching
  # the rest of the app (see Encryptable).
  encrypts :imap_password if encryption_ready?
  encrypts :statement_password if encryption_ready?

  validates :imap_port, numericality: { only_integer: true, in: 1..65_535 }, allow_nil: true
  validates :use_ssl, inclusion: { in: [ true, false ] }

  def configured?
    imap_host.present? && imap_username.present? && imap_password.present?
  end

  # Enabled alone is not enough: without credentials the poller would fail every
  # run. The settings page shows this state as "needs setup".
  def active?
    enabled? && configured?
  end

  def record_checked!(error: nil, alert_received_at: nil)
    attributes = { last_checked_at: Time.current, last_error: error.to_s.presence }
    attributes[:last_alert_at] = alert_received_at if alert_received_at.present?
    update_columns(attributes)
  end

  # A failed check must not move the cursor: last_checked_at is the next
  # window's lower bound, so advancing it after a failed fetch would step the
  # window past mail that was never read.
  def record_failure!(error:)
    update_columns(last_error: error.to_s.presence)
  end
end
