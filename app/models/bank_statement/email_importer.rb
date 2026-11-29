# frozen_string_literal: true

require "digest"

# Saves a monthly e-statement attached to an email as a normal Sure statement.
# A known bank layout is parsed locally; an unknown layout falls back to the
# existing AI pipeline. Either way the owner reviews and publishes the rows.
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

      parsed = parse_statement(attachment)
      statement = AccountStatement.create_from_prepared_upload!(
        family: mailbox.family, account: mapped_account_for(parsed), prepared_upload: prepared, source: :email
      )
      import = prepare_import(statement)
      if parsed
        apply_offline_parse(import, parsed)
      else
        import.process_with_ai_later
      end
      result.created += 1
    rescue AccountStatement::DuplicateUploadError => duplicate
      begin
        prepare_import(duplicate.statement)
        result.duplicates += 1
      rescue => error
        result.failed += 1
        record_error(error, attachment: attachment)
      end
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
    def apply_offline_parse(import, parsed)
      return if import.rows_count.positive? || parsed.nil?

      if parsed
        import.update!(
          document_type: "bank_statement",
          extracted_data: { "document_type" => "bank_statement", "transactions" => parsed[:transactions] },
          ai_summary: "#{parsed[:bank]} statement parsed offline"
        )
        import.generate_rows_from_extracted_data
      end
    end

    def parse_statement(attachment)
      BankStatement::OfflineParser.parse(
        attachment.body,
        password: mailbox.statement_password,
        sender: message.sender,
        subject: message.subject
      )
    rescue Pdf::Decryptor::InvalidPassword
      # A wrong statement password is a user action, not an unsupported format.
      # Surface it as a failed import instead of sending the locked PDF to AI.
      raise
    rescue => error
      Rails.logger.warn("Offline statement parse skipped: #{error.class}: #{error.message}")
      nil
    end

    def mapped_account_for(parsed)
      return nil unless parsed && parsed[:bank_key].present?

      mappings = mailbox.family.bank_alert_account_mappings.where(bank_key: parsed[:bank_key])

      if parsed[:account_last4].present?
        mapped = mappings.find_by(account_last4: parsed[:account_last4])
        return mapped.account if mapped
      end

      # AU masks the account number to three digits in the PDF body. Narrow an
      # existing last-four mapping only when exactly one mapping ends that way.
      return nil if parsed[:account_last3].blank?

      matches = mappings.select { |mapping| mapping.account_last4.end_with?(parsed[:account_last3]) }
      matches.first.account if matches.one?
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
