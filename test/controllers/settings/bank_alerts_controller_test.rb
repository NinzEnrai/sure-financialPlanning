require "test_helper"

class Settings::BankAlertsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    enable_preview(@user)
    sign_in @user
    @family = families(:dylan_family)
    @account = accounts(:depository)
    FeatureFlags.stubs(:bank_alert_email?).returns(true)
  end

  test "renders the page for an admin with preview features enabled" do
    get settings_bank_alerts_url

    assert_response :success
    assert_includes response.body, "Automatic Indian bank transactions"
    assert_includes response.body, "AU Bank email alerts"
    assert_not_includes response.body, "Monthly e-statements work too"
    assert_not_includes response.body, "PDF statement password"
    assert_includes response.body, "Parse a statement offline"
    assert_select "form[action=?] input[type=file][accept='application/pdf']", imports_path, minimum: 1
    assert_not_includes response.body, "SMS upload"
    assert_not_includes response.body, "Phone or SMS forwarding"
  end

  test "shows the email controls disabled when the email flag is off" do
    FeatureFlags.stubs(:bank_alert_email?).returns(false)

    get settings_bank_alerts_url

    assert_response :success
    assert_includes response.body, "Email import is disabled"
  end

  test "redirects users without preview features" do
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => false))

    get settings_bank_alerts_url

    assert_redirected_to root_url
    assert_match(/preview/i, flash[:alert])
  end

  test "redirects non-admin members" do
    sign_in users(:family_member)

    get settings_bank_alerts_url

    assert_redirected_to accounts_url
  end

  test "saves the mailbox settings" do
    patch settings_bank_alerts_url, params: {
      bank_alert_mailbox: {
        email_address: "alerts@example.com",
        imap_host: "imap.gmail.com",
        imap_port: 993,
        imap_username: "alerts@example.com",
        imap_password: "new-app-password",
        imap_folder: "BankAlerts",
        use_ssl: "1",
        enabled: "1"
      }
    }

    assert_redirected_to settings_bank_alerts_url
    mailbox = @family.reload.bank_alert_mailbox
    assert_equal "imap.gmail.com", mailbox.imap_host
    assert_equal "BankAlerts", mailbox.imap_folder
    assert_equal "new-app-password", mailbox.imap_password
    assert mailbox.enabled?
  end

  test "keeps the saved password when the password field is left blank" do
    mailbox = bank_alert_mailboxes(:demo)
    original = mailbox.imap_password

    patch settings_bank_alerts_url, params: {
      bank_alert_mailbox: { imap_host: "imap.example.org", imap_password: "" }
    }

    assert_redirected_to settings_bank_alerts_url
    assert_equal "imap.example.org", mailbox.reload.imap_host
    assert_equal original, mailbox.imap_password
  end

  test "enqueues a mailbox check" do
    mailbox = bank_alert_mailboxes(:demo)

    assert_enqueued_with(job: BankAlertMailboxSyncJob, args: [ mailbox.id ]) do
      post check_now_settings_bank_alerts_url
    end

    assert_redirected_to settings_bank_alerts_url
  end

  test "does not enqueue a check when the mailbox is not configured" do
    mailbox = bank_alert_mailboxes(:demo)
    mailbox.update!(imap_host: nil)

    assert_no_enqueued_jobs only: BankAlertMailboxSyncJob do
      post check_now_settings_bank_alerts_url
    end

    assert_redirected_to settings_bank_alerts_url
  end

  test "creates an account mapping" do
    assert_difference -> { @family.bank_alert_account_mappings.count }, 1 do
      post mappings_settings_bank_alerts_url, params: {
        bank_alert_account_mapping: {
          bank_key: "hdfc",
          account_last4: "1234",
          account_id: @account.id
        }
      }
    end

    assert_redirected_to settings_bank_alerts_url
    mapping = @family.bank_alert_account_mappings.last
    assert_equal "hdfc", mapping.bank_key
    assert_equal "1234", mapping.account_last4
    assert_equal @account, mapping.account
  end

  test "rejects an invalid last four digits mapping" do
    assert_no_difference -> { BankAlertAccountMapping.count } do
      post mappings_settings_bank_alerts_url, params: {
        bank_alert_account_mapping: { bank_key: "hdfc", account_last4: "12", account_id: @account.id }
      }
    end

    assert_redirected_to settings_bank_alerts_url
    assert flash[:alert].present?
  end

  test "assigns an unmatched alert and imports it" do
    alert = unmatched_alert
    assert_equal "unmatched", alert.status

    patch assign_alert_settings_bank_alerts_url(alert), params: { account_id: @account.id }

    assert_redirected_to settings_bank_alerts_url
    alert.reload
    assert_equal "imported", alert.status
    assert_equal @account, alert.entry.account
    assert_equal BigDecimal("100"), alert.entry.amount
    assert_equal "expense", alert.entry.classification
    assert @family.bank_alert_account_mappings.exists?(bank_key: "hdfc", account_last4: "4444")
  end

  test "retries a failed alert after the parser can make sense of it" do
    alert = @family.bank_alerts.create!(
      external_id: "test:retry",
      channel: "relay",
      body: "Rs. 100.00 debited from A/c XX1234 on 28-11-26 to test@ybl",
      bank_key: "hdfc",
      direction: "debit",
      amount: 100,
      currency: "INR",
      occurred_on: Date.new(2026, 11, 28),
      account_last4: "1234",
      status: "failed",
      received_at: Time.current
    )
    @family.bank_alert_account_mappings.create!(account: @account, bank_key: "hdfc", account_last4: "1234")

    post retry_alert_settings_bank_alerts_url(alert)

    assert_redirected_to settings_bank_alerts_url
    assert_equal "imported", alert.reload.status
  end

  test "ignores an alert without creating a transaction" do
    alert = unmatched_alert

    assert_no_difference -> { Entry.count } do
      patch ignore_alert_settings_bank_alerts_url(alert)
    end

    assert_redirected_to settings_bank_alerts_url
    assert_equal "ignored", alert.reload.status
  end

  test "shows an Ignore all button when alerts need attention" do
    unmatched_alert

    get settings_bank_alerts_url

    assert_response :success
    assert_select "form[action=?]", ignore_all_alerts_settings_bank_alerts_path
    assert_includes response.body, "Ignore all"
  end

  test "ignores every alert that needs attention" do
    unmatched = unmatched_alert
    failed = @family.bank_alerts.create!(
      external_id: "test:failed-#{SecureRandom.hex(4)}",
      channel: "email",
      body: "not a transaction alert",
      status: "failed",
      received_at: Time.current
    )
    pending = @family.bank_alerts.create!(
      external_id: "test:pending-#{SecureRandom.hex(4)}",
      channel: "email",
      body: "pending alert",
      status: "pending",
      received_at: Time.current
    )

    assert_no_difference -> { Entry.count } do
      patch ignore_all_alerts_settings_bank_alerts_url
    end

    assert_redirected_to settings_bank_alerts_url
    assert_equal "ignored", unmatched.reload.status
    assert_equal "ignored", failed.reload.status
    assert_equal "pending", pending.reload.status
    assert_equal "Ignored 2 alerts.", flash[:notice]
  end

  test "removes a mapping" do
    mapping = @family.bank_alert_account_mappings.create!(account: @account, bank_key: "hdfc", account_last4: "1234")

    assert_difference -> { @family.bank_alert_account_mappings.count }, -1 do
      delete mapping_settings_bank_alerts_url(mapping)
    end

    assert_redirected_to settings_bank_alerts_url
  end

  private
    def enable_preview(user)
      user.update!(preferences: user.preferences.to_h.merge("preview_features_enabled" => true))
    end

    def unmatched_alert
      @family.bank_alerts.create!(
        external_id: "test:unmatched-#{SecureRandom.hex(4)}",
        channel: "relay",
        body: "Rs. 100.00 debited from A/c XX4444 on 28-11-26 to test@ybl",
        bank_key: "hdfc",
        direction: "debit",
        amount: 100,
        currency: "INR",
        occurred_on: Date.new(2026, 11, 28),
        account_last4: "4444",
        status: "unmatched",
        received_at: Time.current
      )
    end
end
