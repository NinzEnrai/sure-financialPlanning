require "test_helper"

class BankStatement::EmailImporterTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @mailbox = bank_alert_mailboxes(:demo)
    @mailbox.update!(statement_password: "secret")
    @family = @mailbox.family
  end

  test "saves a PDF attachment as a statement import and enqueues extraction" do
    message = message_with_attachment

    assert_difference -> { AccountStatement.count }, 1 do
      assert_difference -> { PdfImport.count }, 1 do
        assert_enqueued_with(job: ProcessPdfJob) do
          result = BankStatement::EmailImporter.new(mailbox: @mailbox, message: message).call
          assert_equal 1, result.created
        end
      end
    end

    statement = AccountStatement.order(:created_at).last
    assert_equal "email", statement.source
    assert_equal "statement.pdf", statement.filename
    assert_equal "secret", statement.pdf_imports.last.pdf_password
  end

  test "does not duplicate an attachment that was already imported" do
    BankStatement::EmailImporter.new(mailbox: @mailbox, message: message_with_attachment).call

    assert_no_difference -> { AccountStatement.count } do
      assert_no_difference -> { PdfImport.count } do
        result = BankStatement::EmailImporter.new(mailbox: @mailbox, message: message_with_attachment).call
        assert_equal 1, result.duplicates
      end
    end
  end

  test "records a failure when the statement cannot be stored" do
    message = message_with_attachment
    message.attachments.first.body = "not a pdf"

    assert_no_difference -> { PdfImport.count } do
      result = BankStatement::EmailImporter.new(mailbox: @mailbox, message: message).call
      assert_equal 1, result.failed
    end

    assert DebugLogEntry.where(family: @family, category: "bank_alerts").exists?
  end

  private
    def message_with_attachment
      content = file_fixture("imports/sample_bank_statement.pdf").binread
      BankAlert::ImapClient::Message.new(
        message_id: "statement-email-#{SecureRandom.hex(4)}",
        sender: "estatements@aubank.in",
        subject: "AU Small Finance Bank Account Statement",
        body: "Your statement is attached.",
        received_at: Time.zone.parse("2026-11-28 12:00:00"),
        attachments: [
          BankAlert::ImapClient::Attachment.new(filename: "statement.pdf", content_type: "application/pdf", body: content)
        ]
      )
    end
end