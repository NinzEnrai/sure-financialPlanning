# frozen_string_literal: true

# One inbox per family for Indian bank transaction alerts. The app polls it over
# IMAP (Gmail app password or any IMAP provider) and turns every unseen message
# into a transaction through BankAlert::Ingestor.
#
# The same row owns the ingest token used by the phone/SMS forwarding relay, so a
# family configures both channels from one settings page. The token is a random
# 24-byte hex string, not a password: it only allows appending alerts to this
# family's inbox and cannot read or change anything.
class BankAlertMailbox < ApplicationRecord
  include Encryptable

  belongs_to :family
  has_many :bank_alerts, dependent: :destroy
  has_many :bank_alert_account_mappings, dependent: :destroy

  # IMAP passwords are app passwords (Gmail, Fastmail, etc.), so they are secrets
  # at rest just like provider credentials. Encryption is optional in development,
  # matching the rest of the app (see Encryptable).
  encrypts :imap_password if encryption_ready?

  after_initialize :ensure_ingest_token, if: :new_record?
  before_validation :ensure_ingest_token

  validates :ingest_token, presence: true, uniqueness: true
  validates :imap_port, numericality: { only_integer: true, in: 1..65_535 }, allow_nil: true
  validates :use_ssl, inclusion: { in: [ true, false ] }

  class << self
    def generate_ingest_token
      SecureRandom.hex(24)
    end
  end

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

  def regenerate_ingest_token!
    update!(ingest_token: self.class.generate_ingest_token)
  end

  private
    def ensure_ingest_token
      self.ingest_token = self.class.generate_ingest_token if ingest_token.blank?
    end
end
