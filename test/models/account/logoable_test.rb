require "test_helper"

class Account::LogoableTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:depository)
  end

  test "uses the bundled AU icon from the account name" do
    @account.update!(name: "AU Savings", institution_name: nil, institution_domain: nil)

    assert_includes @account.logo_url, "institutions/au-small-finance"
  end

  test "prefers Zerodha Coin over the plain Zerodha icon" do
    @account.update!(name: "Zerodha Coin", institution_name: nil, institution_domain: nil)

    assert_includes @account.logo_url, "institutions/zerodha-coin"
  end

  test "uses the bundled Zerodha icon for Kite" do
    @account.update!(name: "Kite holdings", institution_name: nil, institution_domain: nil)

    assert_includes @account.logo_url, "institutions/zerodha"
  end

  test "does not mistake another coin-named account for Zerodha Coin" do
    @account.update!(name: "Coinbase wallet", institution_name: nil, institution_domain: nil)

    assert_not_includes @account.logo_url.to_s, "institutions/zerodha-coin"
  end

  test "leaves an unknown institution on its normal fallback" do
    @account.update!(name: "Local credit union", institution_name: nil, institution_domain: nil)

    assert_not_includes @account.logo_url.to_s, "institutions/"
  end
end
