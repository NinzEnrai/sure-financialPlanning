require "test_helper"

class BankStatement::EmailImporterTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include EntriesTestHelper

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

  test "parses a recognised bank layout offline and does not enqueue the AI job" do
    message = message_with_attachment(body: au_statement_pdf)

    assert_no_enqueued_jobs do
      assert_difference -> { AccountStatement.count }, 1 do
        result = BankStatement::EmailImporter.new(mailbox: @mailbox, message: message).call
        assert_equal 1, result.created
      end
    end

    import = PdfImport.order(:created_at).last
    assert_equal "bank_statement", import.document_type
    assert_equal 2, import.rows_count
    assert_equal 2, import.extracted_transactions.size
    assert_match(/parsed offline/, import.ai_summary)
  end

  test "an offline statement whose transactions are all already recorded completes" do
    account = accounts(:depository)
    BankAlertAccountMapping.create!(
      family: @family, account: account, bank_key: "au", account_last4: "9012"
    )
    create_transaction(account: account, date: Date.new(2026, 11, 5), amount: 1250, name: "SWIGGY")
    create_transaction(account: account, date: Date.new(2026, 11, 6), amount: -5000, name: "SALARY")

    result = BankStatement::EmailImporter.new(
      mailbox: @mailbox,
      message: message_with_attachment(body: au_statement_pdf)
    ).call

    assert_equal 1, result.created
    import = PdfImport.order(:created_at).last
    assert_equal 0, import.rows_count
    assert import.complete?, "expected complete status, got #{import.status}"
    assert_equal 2, import.reconciled_entries.count
  end

  test "offline parsing keeps bank details so assigning an account learns the mapping" do
    result = BankStatement::EmailImporter.new(
      mailbox: @mailbox,
      message: message_with_attachment(body: au_statement_pdf)
    ).call

    assert_equal 1, result.created
    import = PdfImport.order(:created_at).last
    assert_nil import.account
    assert_equal "au", import.extracted_data["bank_key"]
    assert_equal "9012", import.extracted_data["account_last4"]
    assert_equal "pending", import.status
    assert_equal 2, import.rows_count

    account = accounts(:depository)
    import.assign_account!(account)

    mapping = @family.bank_alert_account_mappings.find_by!(bank_key: "au", account_last4: "9012")
    assert_equal account, mapping.account
  end

  test "offline parsing syncs mappings so extracted categories are not dropped" do
    parsed = {
      bank: "AU Small Finance Bank",
      bank_key: "au",
      account_last4: "9012",
      account_last3: "012",
      transactions: [
        {
          "date" => "2026-11-05",
          "name" => "SWIGGY",
          "amount" => "-1250.00",
          "category" => "Groceries",
          "reference" => "ref",
          "notes" => "",
          "balance" => "24500.75"
        }
      ]
    }
    BankStatement::OfflineParser.stubs(:parse).returns(parsed)

    result = BankStatement::EmailImporter.new(
      mailbox: @mailbox,
      message: message_with_attachment(body: au_statement_pdf)
    ).call

    assert_equal 1, result.created
    import = PdfImport.order(:created_at).last
    mapping = import.mappings.categories.find_by!(key: "Groceries")
    assert mapping.create_when_empty?
    assert_nil mapping.mappable
  end

  test "assigns the statement account from the bank and last four digits" do
    account = @family.accounts.first
    BankAlertAccountMapping.create!(
      family: @family, account: account, bank_key: "au", account_last4: "9012"
    )

    BankStatement::EmailImporter.new(mailbox: @mailbox, message: message_with_attachment(body: au_statement_pdf)).call

    statement = AccountStatement.order(:created_at).last
    assert_equal account, statement.account
    assert_equal account, statement.pdf_imports.last.account
  end

  test "uses a masked three-digit account suffix to narrow an existing mapping" do
    account = @family.accounts.first
    BankAlertAccountMapping.create!(
      family: @family, account: account, bank_key: "au", account_last4: "8996"
    )

    BankStatement::EmailImporter.new(
      mailbox: @mailbox,
      message: message_with_attachment(body: au_statement_pdf(account_line: "(XXXXXXXXXXXXX996)"))
    ).call

    assert_equal account, AccountStatement.order(:created_at).last.account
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
    def message_with_attachment(body: nil)
      content = body || file_fixture("imports/sample_bank_statement.pdf").binread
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

    def au_statement_pdf(account_line: "Account Number: 123456789012")
      document = HexaPDF::Document.new
      page = document.pages.add
      canvas = page.canvas
      canvas.font("Helvetica", size: 8)
      canvas.text("AU Small Finance Bank", at: [ 40, 780 ])
      canvas.text(account_line, at: [ 40, 765 ])
      canvas.text("Date", at: [ 40, 730 ])
      canvas.text("Particulars", at: [ 100, 730 ])
      canvas.text("Withdrawal", at: [ 390, 730 ])
      canvas.text("Deposit", at: [ 470, 730 ])
      canvas.text("Balance", at: [ 540, 730 ])
      canvas.text("05-11-2026", at: [ 40, 700 ])
      canvas.text("SWIGGY", at: [ 100, 700 ])
      canvas.text("1,250.00", at: [ 390, 700 ])
      canvas.text("24,500.75", at: [ 540, 700 ])
      canvas.text("06-11-2026", at: [ 40, 680 ])
      canvas.text("SALARY", at: [ 100, 680 ])
      canvas.text("5,000.00", at: [ 470, 680 ])
      canvas.text("29,500.75", at: [ 540, 680 ])
      output = StringIO.new
      document.write(output)
      output.string
    end
end
