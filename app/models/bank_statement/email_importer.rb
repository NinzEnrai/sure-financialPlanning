# frozen_string_literal: true

require "digest"

# Saves a monthly e-statement attached to an email as a normal Sure statement
# and sends it through the existing AI import pipeline. The owner still reviews
# and publishes the extracted transactions, exactly as with a manual upload.
class BankStatement::EmailImporter
  MAX_PDF_BYTES = 25.megabytes

  Result = Struct.new(:created, :duplicates, :failed, keyword_init: true)

  def initialize(mailbox:, message:)
    @mailbox = mailbox
    @message = message
    @result = Result.new(created: 0, duplicates: 0, failed: 0)
  end

  def call
    pdf_attachments.each { |attachment| import_attachment(attachment) }
    result
  rescue => error
    record_error(error)
    result
  end

  private
    attr_reader :mailbox, :message, :result

    def pdf_attachments
      Array(message.attachments).select do |attachment|
        attachment.content_type == "application/pdf" &&
          attachment.body.present? &&
          attachment.body.bytesize <= MAX_PDF_BYTES
      end
    end

    def import_attachment(attachment)
      unless attachment.body.to_s.start_with?("%PDF")
        raise AccountStatement::InvalidUploadError, "Attachment is not a valid PDF"
      end

      prepared = AccountStatement::PreparedUpload.new(
        content: attachment.body,
        filename: attachment.filename.presence || "statement.pdf",
        content_type: "application/pdf",
        byte_size: attachment.body.bytesize,
        checksum: Digest::MD5.base64digest(attachment.body),
        content_sha256: Digest::SHA256.hexdigest(attachment.body)
      )

      statement = AccountStatement.create_from_prepared_upload!(
        family: mailbox.family, account: nil, prepared_upload: prepared, source: :email
      )
      import = prepare_import(statement)
      apply_offline_parse(import, attachment)
      result.created += 1
    rescue AccountStatement::DuplicateUploadError => duplicate
      prepare_import(duplicate.statement)
      result.duplicates += 1
    rescue => error
      result.failed += 1
      record_error(error, attachment: attachment)
    end

    def prepare_import(statement)
      import = PdfImport.create_from_statement!(statement: statement)
      import.update!(pdf_password: mailbox.statement_password) if mailbox.statement_password.present?
      import
    end

    # AU and other configured bank layouts are parsed locally. AI is only used
    # for a bank whose format is not known yet, so the common case is offline,
    # deterministic and free.
    def apply_offline_parse(import, attachment)
      return if import.rows_count.positive?

      parsed = BankStatement::OfflineParser.parse(
        attachment.body,
        password: mailbox.statement_password,
        sender: mailbox.email_address,
        subject: message.subject
      )

      if parsed
        import.update!(
          document_type: "bank_statement",
          extracted_data: { "document_type" => "bank_statement", "transactions" => parsed[:transactions] },
          ai_summary: "#{parsed[:bank]} statement parsed offline"
        )
        import.generate_rows_from_extracted_data
      else
        import.process_with_ai_later
      end
    end

    def record_error(error, attachment: nil)
      DebugLogEntry.capture(
        category: "bank_alerts",
        level: "error",
        message: "Could not import a statement email attachment: #{error.message}",
        source: "BankStatement::EmailImporter",
        family: mailbox.family,
        provider_key: "bank_alert",
        metadata: {
          mailbox_id: mailbox.id,
          message_id: message.message_id,
          filename: attachment&.filename,
          error_class: error.class.name
        }
      )
    rescue => nested
      Rails.logger.error("Statement email failure could not be recorded: #{nested.class}: #{nested.message}")
    end
end
