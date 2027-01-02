require "test_helper"

class FinancialPlanning::AnnualReviewTest < ActiveSupport::TestCase
  include BalanceTestHelper

  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
  end

  test "covers a rolling twelve months" do
    review = build_review

    assert_equal Date.current.beginning_of_month - 11.months, review.period.start_date
    assert_equal Date.current.end_of_month, review.period.end_date
    assert_match(/\d{4}/, review.period_label)
  end

  test "a review is due when it has never happened or is more than a year old" do
    assert build_review.review_due?

    setting = @family.planning_setting
    setting.update!(last_reviewed_on: Date.current)
    assert_not build_review.review_due?

    setting.update!(last_reviewed_on: 2.years.ago.to_date)
    assert build_review.review_due?
  end

  test "net worth change is measured against the start of the window" do
    review = build_review

    assert_in_delta review.net_worth_now, review.net_worth_start + review.net_worth_change, 0.01
    assert_equal review.net_worth_now, review.net_worth_now_money.amount
  end

  test "net worth change starts from the first tracked balance, not a synthesised zero" do
    family = families(:empty)
    user = User.create!(
      family: family,
      email: "annual-review-#{SecureRandom.hex(4)}@example.com",
      password: user_password_test,
      role: :admin
    )
    account = family.accounts.create!(
      name: "Checking", currency: "USD", balance: 1600, accountable: Depository.new, owner: user
    )
    create_balance(account: account, date: 2.months.ago.to_date, balance: 1000)
    create_balance(account: account, date: Date.current, balance: 1600)

    review = FinancialPlanning::AnnualReview.new(family, user: user)

    # Eleven months of the window predate this household's records; claiming
    # that the whole current net worth arrived during the year would be wrong.
    assert_equal 2.months.ago.to_date, family.balance_sheet.net_worth_tracked_from(period: review.period)
    assert_in_delta 1000, review.net_worth_start, 0.01
    assert_in_delta 600, review.net_worth_change, 0.01
    assert_in_delta 60.0, review.net_worth_change_percent, 0.01
  end

  test "carries the planning page's own figures" do
    review = build_review

    assert_equal @family.balance_sheet.net_worth, review.net_worth_now
    assert_equal review.savings_rate.savings_money, review.savings_rate_money
    assert_kind_of Money, review.contributions_money
    assert_kind_of Hash, review.goal_summary
    assert_operator review.goals_count, :>=, 0
  end

  test "priorities are only the checks that need action" do
    review = build_review

    assert review.priorities.all? { |check| %i[attention watch].include?(check.status) }
  end

  test "goal summary excludes another member's private linked account" do
    family = Family.create!(name: "Review Privacy", currency: "USD", locale: "en", country: "US", timezone: "UTC")
    user = family.users.create!(
      email: "review-viewer-#{SecureRandom.hex(4)}@example.com",
      password: user_password_test, role: :admin
    )
    other = family.users.create!(
      email: "review-other-#{SecureRandom.hex(4)}@example.com",
      password: user_password_test
    )
    visible_account = family.accounts.create!(
      owner: user, accountable: Depository.new,
      name: "Review Visible", currency: "USD", balance: 1_000
    )
    private_account = family.accounts.create!(
      owner: other, accountable: Depository.new,
      name: "Review Private", currency: "USD", balance: 9_000
    )
    family.goals.create!(
      name: "Review Goal", target_amount: 50_000, currency: "USD"
    ) do |g|
      g.goal_accounts.build(account: visible_account)
      g.goal_accounts.build(account: private_account)
    end

    review = FinancialPlanning::AnnualReview.new(family, user: user)

    assert_in_delta 1_000, review.goal_summary[:saved_money].amount.to_f, 0.01
    assert_equal 1, review.goals_count
  end

  private
    def build_review
      FinancialPlanning::AnnualReview.new(@family, user: @user)
    end
end
