require "test_helper"

class BankAlert::IngestorTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    @family.bank_alert_account_mappings.create!(account: @account, bank_key: "hdfc", account_last4: "1234")
  end

  test "imports a debit alert into the mapped account" do
    alert = ingest(
      "Rs. 1,250.00 has been debited from your A/c XX1234 on 28-11-26 to swiggy@ybl (UPI Ref 123456789012). Avl Bal: Rs. 2,48,750.00",
      external_id: "email:hdfc-1"
    )

    assert_equal "imported", alert.status
    entry = alert.entry
    assert_equal @account, entry.account
    assert_equal BigDecimal("1250"), entry.amount
    assert_equal "expense", entry.classification
    assert_equal Date.new(2026, 11, 28), entry.date
    assert_equal "swiggy@ybl", entry.name
    assert_equal "bank_alert", entry.source
    assert_equal "bank_alert_hdfc_1234_123456789012", entry.external_id
    assert_equal "hdfc", entry.transaction.extra.dig("bank_alert", "bank_key")
    assert_equal "1234", entry.transaction.extra.dig("bank_alert", "account_last4")
  end

  test "imports a credit alert as a positive amount" do
    alert = ingest(
      "Your A/c XX1234 has been credited with INR 50,000.00 on 28-11-26 from ACME PAYROLL.",
      external_id: "email:hdfc-2"
    )

    assert_equal "imported", alert.status
    assert_equal "credit", alert.direction
    assert_equal BigDecimal("-50000"), alert.entry.amount
    assert_equal "income", alert.entry.classification
    assert_equal "ACME PAYROLL", alert.payee
  end

  test "uses the full bank narration as the imported transaction name" do
    @family.bank_alert_account_mappings.create!(account: @account, bank_key: "au", account_last4: "2996")

    alert = ingest(
      "Dear Customer, Namaskar! Your AU Bank A/C X2996 is credited with INR 2,824.41 on 02-JAN-2027, on account of NEFT CR-UTIBN62027010253742626 -ZERODHA. The available balance in your A/C is INR 52,780.84. Please note, the cheque deposit is subject to realization.",
      external_id: "email:au-full-name",
      sender: "cbsalerts@au.bank.in"
    )

    assert_equal "imported", alert.status
    assert_equal "NEFT CR-UTIBN62027010253742626 -ZERODHA", alert.entry.name
  end

  test "leaves an alert unmatched when no account mapping exists" do
    alert = ingest(
      "Rs. 99.00 debited from A/c XX9999 on 28-11-26 to chaipoint@ybl",
      external_id: "email:unknown-last4"
    )

    assert_equal "unmatched", alert.status
    assert_nil alert.entry
  end

  test "matches a mapping by last four digits when the bank differs" do
    @family.bank_alert_account_mappings.create!(account: @account, bank_key: "icici", account_last4: "4321")

    alert = ingest(
      "Rs. 99.00 debited from A/c XX4321 on 28-11-26 to chaipoint@ybl",
      external_id: "email:bank-mismatch"
    )

    assert_equal "imported", alert.status
    assert_equal @account, alert.entry.account
  end

  test "does not guess between same-last-four mappings from different banks" do
    @family.bank_alert_account_mappings.create!(
      account: accounts(:credit_card), bank_key: "icici", account_last4: "1234"
    )

    alert = ingest(
      "Rs. 99.00 debited from A/c XX1234 on 28-11-26 to chaipoint@ybl",
      external_id: "email:ambiguous-bank", sender: "alerts@axisbank.com"
    )

    assert_equal "unmatched", alert.status
    assert_nil alert.account
  end

  test "stores an unparseable alert as failed without creating an entry" do
    assert_no_difference -> { Entry.count } do
      alert = ingest("Your statement is ready to view in the app.", external_id: "email:not-an-alert")

      assert_equal "failed", alert.status
      assert_match(/debit or credit/i, alert.error)
    end
  end

  test "re-delivering the same external id does not duplicate the entry" do
    text = "Rs. 40.00 debited from A/c XX1234 on 28-11-26 to chai@ybl"

    first = ingest(text, external_id: "email:repeat")
    assert_equal "imported", first.status

    assert_no_difference -> { Entry.count } do
      second = ingest(text, external_id: "email:repeat")
      assert_equal first.id, second.id
      assert_equal "imported", second.status
    end
  end

  test "enqueues rules after a successful import" do
    assert_enqueued_with(job: ApplyRulesJob) do
      ingest("Rs. 20.00 debited from A/c XX1234 on 28-11-26 to chai@ybl", external_id: "email:rules")
    end
  end

  test "imports the same transaction from SMS and email once using the bank reference" do
    @family.bank_alert_account_mappings.create!(account: @account, bank_key: "hdfc", account_last4: "4321")
    sms = fixture_alert("01_hdfc_sms_upi_debit.txt")
    email = fixture_alert("06_hdfc_email_duplicate_of_01.txt")

    assert_difference -> { Entry.count }, 1 do
      sms_alert = ingest(
        sms[:body], external_id: "sms:fixture-01", channel: "sms",
        sender: sms[:sender], received_at: sms[:received_at]
      )
      email_alert = ingest(
        email[:body], external_id: "email:fixture-06", channel: "email",
        sender: email[:sender], received_at: email[:received_at]
      )

      assert_equal "imported", sms_alert.status
      assert_equal "imported", email_alert.status
      assert_equal sms_alert.entry_id, email_alert.entry_id
    end
  end

  test "falls back to the alert id when no bank reference is available" do
    alert = ingest(
      "Rs. 40.00 debited from A/c XX1234 on 28-11-26 to chai@ybl",
      external_id: "email:no-reference"
    )

    assert_equal "imported", alert.status
    assert_equal "bank_alert_email:no-reference", alert.entry.external_id
  end

  private
    def fixture_alert(name)
      raw = file_fixture("bank_alerts/#{name}").read
      envelope, body = raw.split("\n\n", 2)
      sender = envelope[/^From:\s*(.+)$/, 1]&.strip
      received_at = envelope[/^(?:Received|Date):\s*(.+)$/, 1]

      {
        body: body,
        sender: sender,
        received_at: (Time.zone.parse(received_at) rescue Time.zone.parse("2026-11-12 19:42:00"))
      }
    end

    def ingest(text, external_id:, received_at: Time.zone.parse("2026-11-28 12:00:00"), sender: "alerts@hdfcbank.net", channel: "email")
      BankAlert::Ingestor.new(
        family: @family,
        text: text,
        external_id: external_id,
        channel: channel,
        sender: sender,
        received_at: received_at
      ).call
    end
end
