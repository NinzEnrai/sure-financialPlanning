# frozen_string_literal: true

require "test_helper"

class Trading212ItemsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
  end

  test "select accounts leaves the Add Account modal for Settings at the top level" do
    families(:dylan_family).trading212_items.update_all(scheduled_for_deletion: true)

    provider_panel_modal_redirect "trading212", I18n.t("trading212_items.select_accounts.not_configured")
  end
end
