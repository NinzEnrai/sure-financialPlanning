require "test_helper"

class IbkrItemsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @ibkr_item = ibkr_items(:configured_item)
  end

  # Redirecting back to Bank sync would collapse the open connection row.
  test "sync from the panel re-renders the panel in place" do
    provider_panel_sync "ibkr", @ibkr_item
  end

  # The Accounts page's Sync button posts here too, without the panel's source.
  test "sync from the Accounts page goes back to it" do
    provider_panel_sync_from_accounts "ibkr", @ibkr_item
  end

  test "select_existing_account renders available ibkr accounts" do
    get select_existing_account_ibkr_items_url, params: { account_id: accounts(:investment).id }

    assert_response :success
    assert_includes response.body, ibkr_accounts(:main_account).name
  end

  test "create redirects to accounts on success" do
    assert_difference "IbkrItem.count", 1 do
      post ibkr_items_url, params: {
        ibkr_item: {
          query_id: "QUERYNEW",
          token: "TOKENNEW"
        }
      }
    end

    assert_redirected_to accounts_path
  end

  test "update redirects to accounts on success" do
    patch ibkr_item_url(@ibkr_item), params: {
      ibkr_item: {
        query_id: "",
        token: ""
      }
    }

    assert_redirected_to accounts_path
  end

  test "invalid create from the page shows the error in the panel" do
    provider_panel_invalid_create "ibkr", { query_id: "", token: "" }, "can't be blank"
  end

  test "update from the page re-renders the panel in place instead of leaving for accounts" do
    provider_panel_update "ibkr", @ibkr_item, { query_id: "", token: "" }
  end

  test "complete_account_setup creates investment account and provider link" do
    assert_difference "Account.count", 1 do
      assert_difference "AccountProvider.count", 1 do
        post complete_account_setup_ibkr_item_url(@ibkr_item), params: {
          account_ids: [ ibkr_accounts(:main_account).id ]
        }
      end
    end

    created_account = Account.order(created_at: :desc).first
    assert_equal "Investment", created_account.accountable_type
    assert_equal "brokerage", created_account.accountable.subtype
    assert_redirected_to accounts_path

    ibkr_accounts(:main_account).reload
    assert_equal created_account, ibkr_accounts(:main_account).current_account
  end

  test "link_existing_account links manual investment account" do
    account = accounts(:investment)

    assert_difference "AccountProvider.count", 1 do
      post link_existing_account_ibkr_items_url, params: {
        account_id: account.id,
        ibkr_account_id: ibkr_accounts(:main_account).id
      }
    end

    assert_redirected_to account_path(account)
    ibkr_accounts(:main_account).reload
    assert_equal account, ibkr_accounts(:main_account).current_account
  end

  test "link_existing_account rejects already linked ibkr account" do
    original_account = accounts(:investment)
    ibkr_account = ibkr_accounts(:main_account)
    AccountProvider.create!(account: original_account, provider: ibkr_account)

    replacement_account = Account.create!(
      family: @ibkr_item.family,
      owner: @user,
      name: "Replacement Brokerage Account",
      balance: 2500,
      cash_balance: 2500,
      currency: "USD",
      accountable: Investment.create!(subtype: "brokerage")
    )

    assert_no_difference "AccountProvider.count" do
      post link_existing_account_ibkr_items_url, params: {
        account_id: replacement_account.id,
        ibkr_account_id: ibkr_account.id
      }
    end

    assert_redirected_to account_path(replacement_account)
    assert_equal "This Interactive Brokers account is already linked.", flash[:alert]
    ibkr_account.reload
    assert_equal original_account, ibkr_account.current_account
  end

  test "select accounts leaves the Add Account modal for Settings at the top level" do
    families(:dylan_family).ibkr_items.update_all(scheduled_for_deletion: true)

    provider_panel_modal_redirect "ibkr", I18n.t("ibkr_items.select_accounts.not_configured")
  end

  test "create adds a second connection with a unique default name" do
    assert_difference "@user.family.ibkr_items.count", 1 do
      post ibkr_items_url, params: { ibkr_item: { query_id: "QUERY2", token: "TOKEN2" } }
    end

    assert_redirected_to accounts_path
    assert_equal "Interactive Brokers 2", @user.family.ibkr_items.order(:created_at).last.name
  end

  test "create keeps the connection name the user typed" do
    post ibkr_items_url, params: { ibkr_item: { name: "IBKR Ireland", query_id: "QUERY2", token: "TOKEN2" } }

    assert @user.family.ibkr_items.exists?(name: "IBKR Ireland")
  end

  test "update renames a connection and keeps credentials when left blank" do
    patch ibkr_item_url(@ibkr_item), params: { ibkr_item: { name: "IBKR US", query_id: "", token: "" } }

    @ibkr_item.reload
    assert_equal "IBKR US", @ibkr_item.name
    assert_equal "QUERY123", @ibkr_item.query_id
    assert_equal "TOKEN123", @ibkr_item.token
  end

  test "update with a blank name keeps the current name" do
    patch ibkr_item_url(@ibkr_item), params: { ibkr_item: { name: "", query_id: "", token: "" } }

    assert_equal "Interactive Brokers", @ibkr_item.reload.name
  end

  test "select_accounts opens the connection given by ibkr_item_id" do
    second = @user.family.ibkr_items.create!(name: "IBKR Ireland", query_id: "Q2", token: "T2")

    get select_accounts_ibkr_items_url(ibkr_item_id: second.id)

    assert_redirected_to setup_accounts_ibkr_item_path(second)
  end

  test "select_existing_account only lists accounts from the chosen connection" do
    second = @user.family.ibkr_items.create!(name: "IBKR US", query_id: "Q2", token: "T2")
    other = second.ibkr_accounts.create!(name: "US IBKR", ibkr_account_id: "U7654321", currency: "USD")

    get select_existing_account_ibkr_items_url, params: { account_id: accounts(:investment).id, ibkr_item_id: second.id }

    assert_response :success
    assert_includes response.body, other.name
    assert_not_includes response.body, ibkr_accounts(:main_account).name
  end

  test "invalid create keeps the typed connection name but never the credentials" do
    post ibkr_items_url,
         params: { ibkr_item: { name: "IBKR Ireland", query_id: "", token: "SECRET-TOKEN" } },
         as: :turbo_stream

    assert_turbo_stream status: :unprocessable_entity, action: "replace", target: "ibkr-providers-panel"
    assert_includes response.body, 'value="IBKR Ireland"'
    assert_not_includes response.body, "SECRET-TOKEN"
  end

  test "select_existing_account skips connections scheduled for deletion" do
    @ibkr_item.update!(scheduled_for_deletion: true)

    get select_existing_account_ibkr_items_url, params: { account_id: accounts(:investment).id }

    assert_response :success
    assert_not_includes response.body, ibkr_accounts(:main_account).name
  end
end
