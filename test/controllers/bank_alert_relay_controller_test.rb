require "test_helper"

class BankAlertRelayControllerTest < ActionDispatch::IntegrationTest
  setup do
    @mailbox = bank_alert_mailboxes(:demo)
    @family = @mailbox.family
    @family.bank_alert_account_mappings.create!(
      account: accounts(:depository),
      bank_key: "hdfc",
      account_last4: "1234"
    )
  end

  test "imports a forwarded SMS" do
    post bank_alert_relay_url(token: @mailbox.ingest_token), params: {
      text: "Rs. 1,250.00 debited from A/c XX1234 on 28-11-26 to swiggy@ybl (UPI Ref 123456789012)"
    }

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "imported", body["status"]
    assert_equal 1, @family.bank_alerts.count
    assert_equal BigDecimal("-1250"), @family.bank_alerts.first.entry.amount
  end

  test "accepts a raw text body" do
    post bank_alert_relay_url(token: @mailbox.ingest_token),
         params: "Rs. 75.00 debited from A/c XX1234 on 28-11-26 to chai@ybl",
         headers: { "CONTENT_TYPE" => "text/plain" }

    assert_response :success
    assert_equal "imported", @family.bank_alerts.last.status
  end

  test "returns 404 for an unknown token" do
    post bank_alert_relay_url(token: "not-a-token"), params: { text: "Rs. 10 debited from A/c XX1234" }

    assert_response :not_found
  end

  test "returns 422 when the alert text is blank" do
    post bank_alert_relay_url(token: @mailbox.ingest_token), params: { text: "" }

    assert_response :unprocessable_entity
  end

  test "deduplicates a forwarder retry with the same id" do
    url = bank_alert_relay_url(token: @mailbox.ingest_token)
    params = {
      id: "sms-1",
      text: "Rs. 30.00 debited from A/c XX1234 on 28-11-26 to chai@ybl"
    }

    assert_difference -> { Entry.count }, 1 do
      post url, params: params
      post url, params: params
    end

    assert_equal 1, @family.bank_alerts.count
  end
end
