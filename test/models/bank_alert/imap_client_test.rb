require "test_helper"

class BankAlert::ImapClientTest < ActiveSupport::TestCase
  # Minimal stand-in for Net::IMAP: the client only searches UIDs and fetches
  # raw messages from a selected folder.
  class FakeImap
    attr_reader :fetched_uids

    def initialize(uids, raw)
      @uids = uids
      @raw = raw
      @fetched_uids = []
    end

    def uid_search(_query)
      @uids
    end

    def uid_fetch(uid, _attributes)
      @fetched_uids << uid
      fetch = Struct.new(:attr).new({ "BODY[]" => @raw })
      [ fetch ]
    end

    def uid_store(_uid, _flags, _values); end
    def logout; end
    def disconnect; end
  end

  test "reads every recent message, not only the newest batch" do
    raw = Mail.new(
      from: "alerts@bank.example",
      to: "owner@example.com",
      subject: "Transaction alert",
      body: "Rs. 1,250.00 has been debited from your A/c XX1234."
    ).to_s
    fake = FakeImap.new((1..120).to_a, raw)
    client = BankAlert::ImapClient.new(bank_alert_mailboxes(:demo))
    client.stubs(:connect).returns(fake)
    client.stubs(:disconnect)

    messages = client.fetch_recent(limit: 50, since: 10.days.ago)

    assert_equal 120, messages.size
    assert_equal (1..120).to_a, fake.fetched_uids
  end

  test "reads a statement PDF attached as application/octet-stream" do
    mail = Mail.new
    mail.from "statements@bank.example"
    mail.to "owner@example.com"
    mail.subject "Your monthly statement"
    mail.body "Your monthly statement is attached."
    mail.add_file(filename: "statement.pdf", content: "%PDF-1.4 statement".b, mime_type: "application/octet-stream")

    client = BankAlert::ImapClient.new(bank_alert_mailboxes(:demo))
    fake = FakeImap.new([ 1 ], mail.to_s)
    client.stubs(:connect).returns(fake)
    client.stubs(:disconnect)

    messages = client.fetch_recent(limit: 50, since: 10.days.ago)

    assert_equal 1, messages.size
    assert_equal [ "statement.pdf" ], messages.first.attachments.map(&:filename)
    assert_equal "application/pdf", messages.first.attachments.first.content_type
  end
end
