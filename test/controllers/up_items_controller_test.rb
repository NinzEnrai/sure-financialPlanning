require "test_helper"

class UpItemsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    SyncJob.stubs(:perform_later)

    @up_item = UpItem.create!(
      family: families(:dylan_family),
      name: "Main Up",
      access_token: "up-personal-token"
    )
  end

  # Redirecting back to Bank sync would collapse the open connection row.
  test "sync from the panel re-renders the panel in place" do
    provider_panel_sync "up", @up_item
  end

  # The Accounts page's Sync button posts here too, without the panel's source.
  test "sync from the Accounts page goes back to it" do
    provider_panel_sync_from_accounts "up", @up_item
  end

  # Redirecting back to Bank sync collapses the open connection row.
  test "update from the page re-renders the panel in place" do
    provider_panel_update "up", @up_item, { name: "Renamed Up", access_token: "" }
    assert_equal "Renamed Up", @up_item.reload.name
    assert_equal "up-personal-token", @up_item.access_token
  end

  test "invalid create from the page shows the error in the panel" do
    provider_panel_invalid_create "up", { name: "Second Up", access_token: "" }, "Access token can't be blank"
  end

  # The new connection belongs in Your connections, so the page reloads.
  test "create from the page still reloads Bank sync" do
    provider_panel_create_reloads "up", { name: "Second Up", access_token: "another-token" }
  end

  test "select accounts leaves the Add Account modal for Settings at the top level" do
    UpItem.any_instance.stubs(:credentials_configured?).returns(false)

    provider_panel_modal_redirect "up", I18n.t("up_items.select_accounts.no_credentials_configured"), params: { up_item_id: @up_item.id }
  end
end
