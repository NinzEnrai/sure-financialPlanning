# frozen_string_literal: true

require "net/imap"
require "mail"
require "nokogiri"

# Thin wrapper around Net::IMAP that returns decoded email alerts. Kept separate
# from BankAlert::MailboxSync so the parsing/importing logic is testable without a
# mail server.
class BankAlert::ImapClient
  Message = Struct.new(:message_id, :sender, :subject, :body, :received_at, :attachments, keyword_init: true)
  Attachment = Struct.new(:filename, :content_type, :body, keyword_init: true)

  MAX_PDF_BYTES = 25.megabytes

  def initialize(mailbox)
    @mailbox = mailbox
  end

  # Statements can be read in the mailbox before the daily job runs, so a
  # "recent" search is used for both alerts and statements rather than UNSEEN.
  # A 90-day window covers a monthly statement even if the worker was down for a
  # while; imports are idempotent by message id / attachment checksum.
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
        attachments: extract_attachments(mail)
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

    # Only PDFs are useful here: they are the monthly statements. Images in the
    # email signature are ignored rather than saved as documents.
    def extract_attachments(mail)
      mail.attachments.filter_map do |attachment|
        next unless pdf_attachment?(attachment)

        body = attachment.body.decoded.to_s
        next if body.blank? || body.bytesize > MAX_PDF_BYTES

        Attachment.new(
          filename: attachment.filename.presence || "statement.pdf",
          content_type: "application/pdf",
          body: body
        )
      end
    end

    # Most banks send the e-statement as application/pdf, but some label it
    # application/octet-stream; the filename is then the only signal. Other
    # types (signature images, receipts) are ignored rather than saved.
    def pdf_attachment?(attachment)
      return true if attachment.mime_type == "application/pdf"

      attachment.mime_type == "application/octet-stream" &&
        attachment.filename.to_s.match?(/\.pdf\z/i)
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
