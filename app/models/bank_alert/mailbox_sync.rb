# frozen_string_literal: true

# Polls one family's IMAP mailbox for recent alerts and statements. The IMAP
# client is injected so tests (and a future "check now" preview) can supply a
# fake list of messages without a mail server.
class BankAlert::MailboxSync
  DEFAULT_LIMIT = 50

  Result = Struct.new(:fetched, :imported, :unmatched, :failed, :statements, keyword_init: true)

  def initialize(mailbox, client: nil, limit: DEFAULT_LIMIT)
    @mailbox = mailbox
    @client = client || BankAlert::ImapClient.new(mailbox)
    @limit = limit
  end

  def call
    messages = fetch_messages
    result = Result.new(fetched: messages.size, imported: 0, unmatched: 0, failed: 0, statements: 0)

    messages.each do |message|
      process_message(message, result)
    end

    ApplyRulesJob.perform_later(mailbox.family) if result.imported.positive?
    failure_summary = "#{result.failed} bank alert message(s) could not be imported" if result.failed.positive?
    # A run that skipped messages is not a clean check: surface it on the
    # mailbox instead of setting last_error to nil and looking healthy.
    mailbox.record_checked!(
      alert_received_at: messages.compact.filter_map(&:received_at).max,
      error: failure_summary
    )
    result
  rescue => error
    record_error(error)
    Result.new(fetched: 0, imported: 0, unmatched: 0, failed: 0)
  end

  private
    attr_reader :mailbox, :client, :limit

    # Older/provider clients only expose fetch_unseen; the real IMAP client uses
    # the recent search so a statement read before the check is not missed.
    def fetch_messages
      if client.respond_to?(:fetch_recent)
        # A two-day overlap catches a message delivered around the previous
        # check; the first run looks back far enough for a monthly statement.
        since = mailbox.last_checked_at ? (mailbox.last_checked_at - 2.days) : 90.days.ago
        client.fetch_recent(limit: limit, since: since)
      else
        client.fetch_unseen(limit: limit)
      end
    end

    # One unreadable message must not stop the batch. A poison email would
    # otherwise re-raise on every run, and because a failed check deliberately
    # does not advance the cursor (see record_failure!), that would freeze the
    # window and silently stop every later alert from importing.
    def process_message(message, result)
      if statement_message?(message)
        statements = import_statements(message)
        result.statements += statements.created
        result.failed += statements.failed
        return
      end

      # A promo or image-only mail in the shared inbox has no alert text; there
      # is nothing to import, and it is not a failure.
      return if message.body.blank?

      ingestor = build_ingestor(message)
      alert = ingestor.call
      case alert&.status
      when "imported" then result.imported += 1 unless ingestor.redelivered?
      when "unmatched" then result.unmatched += 1
      when "failed" then result.failed += 1
      end
    rescue => error
      result.failed += 1
      record_message_failure(message, error)
    end

    def record_message_failure(message, error)
      DebugLogEntry.capture(
        category: "bank_alerts",
        level: "error",
        message: "Bank alert message skipped: #{error.class}: #{error.message}".truncate(500),
        source: "BankAlert::MailboxSync",
        family: mailbox.family,
        provider_key: "bank_alert",
        metadata: { mailbox_id: mailbox.id, message_id: message&.message_id, error_class: error.class.name }
      )
    rescue => nested
      Rails.logger.error("Bank alert message failure could not be recorded: #{nested.class}: #{nested.message}")
    end

    def statement_message?(message)
      Array(message.attachments).any? { |attachment| attachment.content_type == "application/pdf" }
    end

    def import_statements(message)
      BankStatement::EmailImporter.new(mailbox: mailbox, message: message).call
    end

    def build_ingestor(message)
      BankAlert::Ingestor.new(
        family: mailbox.family,
        text: message.body,
        external_id: message.message_id,
        channel: "email",
        sender: message.sender,
        subject: message.subject,
        received_at: message.received_at,
        bank_alert_mailbox: mailbox,
        apply_rules: false
      )
    end

    def record_error(error)
      message = "#{error.class}: #{error.message}".truncate(500)
      # Do not advance last_checked_at: a failed fetch leaves the whole window
      # unread, and the next run must retry it rather than skip past it.
      mailbox.record_failure!(error: message)
      DebugLogEntry.capture(
        category: "bank_alerts",
        level: "error",
        message: "Bank alert mailbox check failed: #{error.message}",
        source: "BankAlert::MailboxSync",
        family: mailbox.family,
        provider_key: "bank_alert",
        metadata: { mailbox_id: mailbox.id, host: mailbox.imap_host }
      )
    rescue => nested
      Rails.logger.error("Bank alert mailbox error could not be recorded: #{nested.class}: #{nested.message}")
    end
end
