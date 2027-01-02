require "application_system_test_case"

class Settings::BankAlertsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))
    FeatureFlags.stubs(:bank_alert_email?).returns(true)
    sign_in @user
  end

  test "check now starts a mailbox check instead of saving the form" do
    mailbox = bank_alert_mailboxes(:demo)

    visit settings_bank_alerts_path

    assert_enqueued_with(job: BankAlertMailboxSyncJob, args: [ mailbox.id ]) do
      click_button "Check now"
      assert_text I18n.t("settings.bank_alerts.check_now.started")
    end

    assert_current_path settings_bank_alerts_path
  end

  test "save mailbox still submits the settings form" do
    visit settings_bank_alerts_path

    fill_in "IMAP host", with: "imap.example.org"
    click_button "Save mailbox"

    assert_text I18n.t("settings.bank_alerts.update.saved")
    assert_equal "imap.example.org", bank_alert_mailboxes(:demo).reload.imap_host
  end
end
