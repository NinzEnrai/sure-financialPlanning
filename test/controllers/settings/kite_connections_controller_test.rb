require "test_helper"

class Settings::KiteConnectionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    sign_in @user
    @item = KiteItem.create!(family: @user.family, name: "Zerodha")
  end

  test "refresh now enqueues a portfolio sync when the token is live" do
    @item.update!(access_token: "tok", access_token_expires_at: 1.hour.from_now)

    assert_enqueued_with(job: Kite::SyncPortfolioJob, args: [ @item.id ]) do
      post sync_settings_kite_connection_path
    end

    assert_redirected_to settings_providers_path
    assert_equal "Refreshing your Zerodha holdings now.", flash[:notice]
  end

  test "refresh now redirects to the login when the token has expired" do
    @item.update!(access_token: "tok", access_token_expires_at: 1.hour.ago)

    assert_no_enqueued_jobs only: Kite::SyncPortfolioJob do
      post sync_settings_kite_connection_path
    end

    assert_redirected_to connect_settings_kite_connection_path
  end

  test "refresh now is admin only" do
    sign_in users(:family_member)

    post sync_settings_kite_connection_path

    assert_redirected_to accounts_path
  end
end
