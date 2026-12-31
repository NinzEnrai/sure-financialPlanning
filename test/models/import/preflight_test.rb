# frozen_string_literal: true

require "test_helper"

class Import::PreflightAccountScopeTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
    @private_account = @family.accounts.create!(
      owner: users(:family_member),
      name: "Private Preflight Account #{SecureRandom.hex(4)}",
      accountable: Depository.new,
      balance: 0,
      currency: "USD"
    )
  end

  test "preflight account lookup is limited to accounts accessible to the user" do
    assert_raises(ActiveRecord::RecordNotFound) do
      run_preflight(account_id: @private_account.id)
    end

    response = run_preflight(account_id: accounts(:depository).id)
    assert_equal :ok, response.status

    read_only_account = @family.accounts.create!(
      owner: users(:family_member),
      name: "Read Only Preflight Account #{SecureRandom.hex(4)}",
      accountable: Depository.new,
      balance: 0,
      currency: "USD"
    )
    read_only_account.account_shares.create!(user: @user, permission: "read_only")
    assert_equal :ok, run_preflight(account_id: read_only_account.id).status
  end

  test "preflight account lookup refuses to guess without a user" do
    assert_raises(ActiveRecord::RecordNotFound) do
      Import::Preflight.new(
        family: @family,
        params: preflight_params(account_id: accounts(:depository).id)
      ).call
    end
  end

  private

    def run_preflight(account_id:)
      Import::Preflight.new(
        family: @family,
        user: @user,
        params: preflight_params(account_id: account_id)
      ).call
    end

    def preflight_params(account_id:)
      {
        type: "TransactionImport",
        raw_file_content: "date,amount,name\n2023-01-01,-10.00,Test Transaction",
        date_col_label: "date",
        amount_col_label: "amount",
        name_col_label: "name",
        account_id: account_id
      }
    end
end
