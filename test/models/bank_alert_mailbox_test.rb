require "test_helper"

class BankAlertMailboxTest < ActiveSupport::TestCase
  test "generates an ingest token when built" do
    mailbox = BankAlertMailbox.new(family: families(:empty))

    assert mailbox.ingest_token.present?
    assert mailbox.valid?
  end

  test "configured requires host, username and password" do
    mailbox = bank_alert_mailboxes(:demo)
    assert mailbox.configured?

    mailbox.imap_password = nil
    assert_not mailbox.configured?
  end

  test "active requires enabled and configured" do
    mailbox = bank_alert_mailboxes(:demo)
    assert mailbox.active?

    mailbox.enabled = false
    assert_not mailbox.active?
  end

  test "regenerates the ingest token" do
    mailbox = bank_alert_mailboxes(:demo)
    old_token = mailbox.ingest_token

    mailbox.regenerate_ingest_token!

    assert_not_equal old_token, mailbox.reload.ingest_token
    assert mailbox.ingest_token.present?
  end
end
