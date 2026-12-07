require "test_helper"

class BankAlertMailboxSyncJobTest < ActiveJob::TestCase
  setup do
    FeatureFlags.stubs(:bank_alert_email?).returns(true)
  end

  test "checks one mailbox when given an id" do
    mailbox = bank_alert_mailboxes(:demo)

    BankAlert::MailboxSync.expects(:new).with(mailbox).returns(stub(call: true))
    BankAlertMailboxSyncJob.perform_now(mailbox.id)
  end

  test "checks every enabled mailbox when given no id" do
    mailbox = bank_alert_mailboxes(:demo)

    BankAlert::MailboxSync.expects(:new).with(mailbox).returns(stub(call: true))
    BankAlertMailboxSyncJob.perform_now
  end

  test "does nothing while email import is disabled" do
    FeatureFlags.stubs(:bank_alert_email?).returns(false)

    BankAlert::MailboxSync.expects(:new).never
    BankAlertMailboxSyncJob.perform_now(bank_alert_mailboxes(:demo).id)
  end

  test "skips a mailbox that is not configured" do
    mailbox = bank_alert_mailboxes(:demo)
    mailbox.update!(imap_host: nil)

    BankAlert::MailboxSync.expects(:new).never
    BankAlertMailboxSyncJob.perform_now(mailbox.id)
  end
end
