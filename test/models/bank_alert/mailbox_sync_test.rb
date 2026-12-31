require "test_helper"

class BankAlert::MailboxSyncTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  FakeClient = Struct.new(:messages, :error) do
    def fetch_unseen(limit: 50)
      raise error if error
      messages.first(limit)
    end
  end

  RecentClient = Struct.new(:messages) do
    def fetch_recent(limit: 50, since: nil)
      messages.first(limit)
    end

    def fetch_unseen(limit: 50)
      raise "a seen statement must still be checked"
    end
  end

  setup do
    @family = families(:dylan_family)
    @mailbox = bank_alert_mailboxes(:demo)
    @account = accounts(:depository)
    @family.bank_alert_account_mappings.create!(account: @account, bank_key: "hdfc", account_last4: "1234")
  end

  test "checks recent mail, including messages the user already read" do
    result = BankAlert::MailboxSync.new(@mailbox, client: RecentClient.new([ sample_message ])).call

    assert_equal 1, result.fetched
    assert_equal 1, result.imported
  end

  test "imports every unseen message and records the check" do
    sync = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([ sample_message ]))

    result = sync.call

    assert_equal 1, result.fetched
    assert_equal 1, result.imported
    assert_equal "imported", @family.bank_alerts.find_by(external_id: "message-1").status
    assert @mailbox.reload.last_checked_at.present?
    assert_nil @mailbox.last_error
  end

  test "does not re-import a message that was already synced" do
    first_result = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([ sample_message ])).call
    assert_equal 1, first_result.imported

    second_result = nil
    assert_no_difference -> { Entry.count } do
      assert_no_enqueued_jobs only: ApplyRulesJob do
        second_result = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([ sample_message ])).call
      end
    end

    assert_equal 0, second_result.imported
    assert_equal 1, @family.bank_alerts.where(external_id: "message-1").count
  end

  test "records a connection error and a debug log entry" do
    sync = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([], IOError.new("connection refused")))

    assert_no_difference -> { Entry.count } do
      sync.call
    end

    assert_match(/connection refused/, @mailbox.reload.last_error)
    assert DebugLogEntry.where(family: @family, category: "bank_alerts").exists?
  end

  test "one unreadable message does not abort the batch or freeze the cursor" do
    second = sample_message
    second.message_id = "message-2"
    sync = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([ sample_message, second ]))

    BankAlert::Ingestor.any_instance.stubs(:call).raises(ArgumentError, "alert text is required")

    result = nil
    assert_nothing_raised { result = sync.call }

    assert_equal 2, result.failed
    # The cursor must still move: a failed check deliberately leaves it alone,
    # so a re-raising message would otherwise freeze the window forever.
    assert @mailbox.reload.last_checked_at.present?
    # Skipped messages must not make the mailbox look healthy.
    assert_includes @mailbox.last_error.to_s, "2 bank alert message(s) could not be imported"
    assert DebugLogEntry.where(family: @family, category: "bank_alerts").exists?
  end

  test "a blank non-statement message is skipped without failing the check" do
    blank = sample_message
    blank.message_id = "message-blank"
    blank.body = ""
    sync = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([ blank ]))

    result = sync.call

    assert_equal 1, result.fetched
    assert_equal 0, result.failed
    assert_nil @mailbox.reload.last_error
    assert @mailbox.last_checked_at.present?
    assert_equal 0, @family.bank_alerts.where(external_id: "message-blank").count
  end

  test "a failed check does not advance the cursor past unread mail" do
    @mailbox.update_columns(last_checked_at: 3.days.ago, last_error: nil)
    sync = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([], IOError.new("connection refused")))

    sync.call

    # Moving the cursor here would make the next window start after messages the
    # failed fetch never read.
    assert_in_delta 3.days.ago.to_time.to_f, @mailbox.reload.last_checked_at.to_f, 1
    assert_match(/connection refused/, @mailbox.last_error)
  end

  test "routes a PDF attachment to the statement importer instead of the alert parser" do
    content = file_fixture("imports/sample_bank_statement.pdf").binread
    statement_message = sample_message
    statement_message.attachments = [
      BankAlert::ImapClient::Attachment.new(filename: "statement.pdf", content_type: "application/pdf", body: content)
    ]

    assert_difference -> { AccountStatement.count }, 1 do
      result = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([ statement_message ])).call
      assert_equal 1, result.statements
      assert_equal 0, result.imported
    end

    assert_equal 0, @family.bank_alerts.where(external_id: "message-1").count
  end

  test "counts a failed statement attachment and records the check error" do
    broken = sample_message
    broken.message_id = "message-broken-pdf"
    broken.attachments = [
      BankAlert::ImapClient::Attachment.new(filename: "statement.pdf", content_type: "application/pdf", body: "not a pdf")
    ]

    assert_no_difference -> { AccountStatement.count } do
      result = BankAlert::MailboxSync.new(@mailbox, client: FakeClient.new([ broken ])).call

      assert_equal 1, result.fetched
      assert_equal 0, result.statements
      assert_equal 1, result.failed
    end

    assert_includes @mailbox.reload.last_error.to_s, "could not be imported"
    assert @mailbox.last_checked_at.present?
    assert_equal 0, @family.bank_alerts.where(external_id: "message-broken-pdf").count
  end

  private
    def sample_message
      BankAlert::ImapClient::Message.new(
        message_id: "message-1",
        sender: "alerts@hdfcbank.net",
        subject: "Transaction alert",
        body: "Rs. 1,250.00 has been debited from your A/c XX1234 on 28-11-26 to swiggy@ybl (UPI Ref 123456789012). Avl Bal: Rs. 2,48,750.00",
        received_at: Time.zone.parse("2026-11-28 12:00:00"),
        attachments: []
      )
    end
end
