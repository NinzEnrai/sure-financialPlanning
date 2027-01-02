require "test_helper"

class Account::LogoableTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:depository)
    ActiveStorage.stubs(:urls_expire_in).returns(7.days)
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

  test "a stored logo's URL stays the same through the day, so the browser can cache it" do
    attach_logo

    travel_to Time.zone.local(2026, 11, 10, 9) do
      morning = Account.find(@account.id).stored_logo_url

      travel 8.hours
      assert_equal morning, Account.find(@account.id).stored_logo_url

      travel 1.day
      assert_not_equal morning, Account.find(@account.id).stored_logo_url, "a new day gives a new expiry"
    end
  end

  test "a new logo gets a new URL the same day, so the browser doesn't keep showing the old one" do
    attach_logo

    before = Account.find(@account.id).stored_logo_url

    attach_logo("profile_image.png")

    assert_not_equal before, Account.find(@account.id).stored_logo_url
  end

  test "a stored logo's URL still finds its logo and expires no sooner than configured" do
    attach_logo

    travel_to Time.zone.local(2026, 11, 10, 9) do
      signed_id = Account.find(@account.id).stored_logo_url.split("/")[-2]

      travel 7.days - 1.minute
      assert_equal @account.logo.blob, ActiveStorage::Blob.find_signed(signed_id)

      travel 2.days
      assert_nil ActiveStorage::Blob.find_signed(signed_id), "it expires a day later at most"
    end
  end

  test "with_logo_data preloads what logo_url reads, so a list of accounts doesn't query per account" do
    attach_logo
    AccountProvider.create!(account: @account, provider: plaid_accounts(:one))

    account = Account.with_logo_data.find(@account.id)

    assert account.association(:logo_attachment).loaded?
    assert account.association(:plaid_account).loaded?
    assert account.association(:simplefin_account).loaded?
    assert account.association(:account_providers).loaded?
    assert account.account_providers.all? { |ap| ap.association(:provider).loaded? }

    assert_queries_count(0) do
      assert account.linked?
      assert account.logo.attached?
    end
  end

  private
    def attach_logo(filename = "square-placeholder.png")
      @account.logo.attach(io: file_fixture(filename).open, filename: "logo.png", content_type: "image/png")
    end
end
