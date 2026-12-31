require "test_helper"

class SnaptradeActivitiesFetchJobTest < ActiveJob::TestCase
  setup do
    @family = families(:dylan_family)
    @snaptrade_item = snaptrade_items(:configured_item)
    @snaptrade_account = snaptrade_accounts(:fidelity_401k)

    @account = @family.accounts.create!(
      name: "Linked Investment",
      balance: 50_000,
      cash_balance: 1_500,
      currency: "USD",
      accountable: Investment.new
    )
    @snaptrade_account.ensure_account_provider!(@account)
    @snaptrade_account.update!(activities_fetch_pending: true)
  end

  test "clears pending flag and broadcasts when processing activities fails" do
    SnaptradeItem.any_instance.expects(:broadcast_sync_complete).once
    Provider::Snaptrade.any_instance.expects(:get_account_activities)
      .returns([ { "id" => "activity-1", "type" => "BUY" } ])
    SnaptradeAccount::ActivitiesProcessor.any_instance.expects(:process)
      .raises(StandardError.new("processing failed"))

    SnaptradeActivitiesFetchJob.perform_now(@snaptrade_account, start_date: 1.month.ago.to_date)

    assert_not @snaptrade_account.reload.activities_fetch_pending
    assert_not @snaptrade_item.reload.syncing?, "processing error should not leave the item spinner stuck"
  end
end
