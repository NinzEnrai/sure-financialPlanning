# frozen_string_literal: true

require "net/imap"
require "mail"
require "nokogiri"

# Thin wrapper around Net::IMAP that returns decoded email alerts. Kept separate
# from BankAlert::MailboxSync so the parsing/importing logic is testable without a
# mail server.
class BankAlert::ImapClient
  Message = Struct.new(:message_id, :sender, :subject, :body, :received_at, :pdf_attachment, keyword_init: true)

  def initialize(mailbox)
    @mailbox = mailbox
  end

  # Alerts can be read in the mailbox before the daily job runs, so a "recent"
  # search is used rather than UNSEEN. A 90-day window covers a long outage;
  # imports are idempotent by message id.
  #
  # Every message in the window is read, in batches of the limit argument.
  # Stopping at the newest limit (as this used to) silently dropped the older
  # ones once MailboxSync advanced last_checked_at past them, so a busy mailbox
  # or a long outage permanently lost alerts.
  def fetch_recent(limit: 50, since: 90.days.ago)
    imap = connect
    uids = imap.uid_search([ "SINCE", since.strftime("%d-%b-%Y") ])
    uids.each_slice([ limit.to_i, 1 ].max).flat_map do |batch|
      batch.filter_map { |uid| fetch_message(imap, uid) }
    end
  ensure
    disconnect(imap)
  end

  private
    attr_reader :mailbox

    def connect
      imap = Net::IMAP.new(mailbox.imap_host, port: mailbox.imap_port.presence || 993, ssl: mailbox.use_ssl?)
      imap.login(mailbox.imap_username, mailbox.imap_password)
      imap.select(mailbox.imap_folder.presence || "INBOX")
      imap
    end

    def disconnect(imap)
      imap&.logout
    rescue
      nil
    ensure
      imap&.disconnect
    end

    def fetch_message(imap, uid)
      fetch = imap.uid_fetch(uid, [ "BODY.PEEK[]" ])&.first
      raw = fetch && (fetch.attr["BODY[]"] || fetch.attr["BODY.PEEK[]"])
      return nil if raw.blank?

      mail = Mail.read_from_string(raw)
      message = Message.new(
        message_id: mail.message_id.presence || Digest::SHA256.hexdigest(raw),
        sender: mail.from&.first.presence || mail[:from]&.value,
        subject: mail.subject,
        body: extract_body(mail),
        received_at: mail.date&.to_time || Time.current,
        pdf_attachment: pdf_attachment?(mail)
      )
      imap.uid_store(uid, "+FLAGS", [ :Seen ])
      message
    rescue => error
      Rails.logger.warn("Bank alert email #{uid} skipped: #{error.class}: #{error.message}")
      DebugLogEntry.capture(
        category: "bank_alerts",
        level: "warn",
        message: "Bank alert email #{uid} could not be read: #{error.message}",
        source: "BankAlert::ImapClient",
        family: mailbox.family,
        provider_key: "bank_alert",
        metadata: { mailbox_id: mailbox.id, uid: uid, error_class: error.class.name }
      )
      nil
    end

    # Bank transaction alerts are text; statement PDFs are no longer imported.
    # MailboxSync skips any message with a PDF attachment so a statement is
    # never parsed as an alert. Some banks label PDFs application/octet-stream,
    # so the filename is the fallback signal.
    def pdf_attachment?(mail)
      mail.attachments.any? do |candidate|
        candidate.mime_type == "application/pdf" ||
          (candidate.mime_type == "application/octet-stream" &&
            candidate.filename.to_s.match?(/\.pdf\z/i))
      end
    end

    def extract_body(mail)
      part = if mail.multipart?
        mail.text_part || mail.html_part
      else
        mail
      end
      body = part&.decoded.to_s
      body = body.dup.force_encoding(Encoding::UTF_8).scrub(" ")
      html_to_text(body)
    end

    # Bank emails are often HTML-only. Convert tags that matter for line breaks,
    # then take the text; the parser works on plain text regardless of layout.
    def html_to_text(value)
      return value unless value.match?(/<(?:html|body|div|p|br|table|td|span)\b/i)

      breaked = value.gsub(/<br\s*\/?>/i, "\n").gsub(/<\/(?:p|div|tr|td)>/i, "\n")
      Nokogiri::HTML(breaked).text
    end
end
