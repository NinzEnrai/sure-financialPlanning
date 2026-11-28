require "test_helper"

class BankAlertMailboxTest < ActiveSupport::TestCase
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
end
