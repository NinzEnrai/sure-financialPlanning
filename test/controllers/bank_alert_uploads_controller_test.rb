require "test_helper"

class BankAlertUploadsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    @token = @family.signed_id(purpose: :bank_alert_upload)
    @family.bank_alert_account_mappings.create!(
      account: @account, bank_key: "au", account_last4: "1234"
    )
    FeatureFlags.stubs(:bank_alert_sms?).returns(true)
  end

  test "is unavailable while SMS upload is disabled" do
    FeatureFlags.stubs(:bank_alert_sms?).returns(false)

    post bank_alert_upload_path(token: @token), params: { messages: [ { body: "hello" } ] }, as: :json

    assert_response :not_found
  end

  test "imports a matched AU Bank SMS" do
    assert_difference -> { @family.bank_alerts.count }, 1 do
      assert_difference -> { Entry.count }, 1 do
        post bank_alert_upload_path(token: @token), params: {
          messages: [
            {
              body: "Rs. 1,250.00 has been debited from your A/c XX1234 on 28-11-26 to swiggy@ybl (UPI Ref 123456789012). Avl Bal: Rs. 2,48,750.00",
              sender: "AD-AUBANK",
              received_at: "2026-12-06T20:00:00+05:30"
            }
          ]
        }, as: :json
      end
    end

    assert_response :success
    json = JSON.parse(response.body)
    assert_equal 1, json["received"]
    assert_equal 1, json["imported"]
    alert = @family.bank_alerts.last
    assert_equal "sms", alert.channel
    assert_equal "imported", alert.status
    assert_equal "au", alert.bank_key
  end

  test "accepts a single form post for the clipboard shortcut" do
    assert_difference -> { @family.bank_alerts.count }, 1 do
      post bank_alert_upload_path(token: @token), params: {
        body: "Rs. 1,250.00 has been debited from your A/c XX1234 on 28-11-26 to swiggy@ybl. Avl Bal: Rs. 2,48,750.00",
        sender: "AD-AUBANK"
      }
    end

    assert_response :success
    assert_equal 1, JSON.parse(response.body)["imported"]
  end

  test "keeps an unmatched SMS for review" do
    post bank_alert_upload_path(token: @token), params: {
      messages: [ { body: "Rs. 100.00 debited from A/c XX9999 on 28-11-26", sender: "AD-AUBANK" } ]
    }, as: :json

    assert_response :success
    assert_equal 1, JSON.parse(response.body)["unmatched"]
    assert_equal "unmatched", @family.bank_alerts.last.status
  end

  test "rejects an invalid token" do
    post bank_alert_upload_path(token: "not-a-token"), params: { messages: [ { body: "hello" } ] }, as: :json

    assert_response :unauthorized
  end

  test "rejects an empty batch" do
    post bank_alert_upload_path(token: @token), params: { messages: [] }, as: :json

    assert_response :unprocessable_entity
  end
end
