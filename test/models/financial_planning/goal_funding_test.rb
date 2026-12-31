require "test_helper"

class FinancialPlanning::GoalFundingTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
  end

  test "rolls dated goals into the monthly requirement, pace and gap" do
    stub_goals([ fake_goal(required: 100, pace: 40, behind: true) ])

    funding = build_funding

    assert_equal 1, funding.rows.size
    assert_in_delta 100, funding.total_required_monthly.to_f, 0.01
    assert_in_delta 40, funding.total_pace.to_f, 0.01
    assert_in_delta 60, funding.total_gap.to_f, 0.01
    assert_equal 1, funding.behind_count
    assert_not funding.on_track?
  end

  test "presents high-priority goals first" do
    stub_goals([
      fake_goal(required: 100, pace: 0, behind: true, priority: "low"),
      fake_goal(required: 100, pace: 0, behind: true, priority: "high"),
      fake_goal(required: 100, pace: 0, behind: true, priority: "medium")
    ])

    funding = build_funding

    assert_equal %w[high medium low], funding.rows.map(&:priority)
    assert_equal 1, funding.high_priority_count
  end

  test "no gap when the pace covers every dated goal" do
    stub_goals([ fake_goal(required: 100, pace: 120, behind: false) ])

    funding = build_funding

    assert funding.on_track?
    assert_equal 0, funding.total_gap
  end

  test "undated, maintained and paused goals are listed but not summed" do
    undated = fake_goal(required: 100, pace: 0, behind: false, target_date: nil)
    paused = fake_goal(required: 100, pace: 0, behind: false, paused: true)
    maintained = fake_goal(required: 100, pace: 0, behind: false, maintained: true)
    stub_goals([ undated, paused, maintained ])

    funding = build_funding

    assert_equal 3, funding.goals.size
    assert_empty funding.rows
    assert_equal 0, funding.total_required_monthly
  end

  test "a household without goals is empty rather than on track" do
    stub_goals([])

    funding = build_funding

    assert funding.empty?
    assert_equal 0, funding.total_required_monthly
    assert_equal 0, funding.total_gap
  end

  test "shared-account goals split the account's pace instead of each claiming it" do
    family = families(:empty)
    account = family.accounts.create!(
      name: "Shared savings", currency: "USD", balance: 30_000, accountable: Depository.new
    )
    create_transaction(account: account, amount: -30_000, date: 30.days.ago.to_date)
    create_real_goal(family, "Shared A", account, 15_000)
    create_real_goal(family, "Shared B", account, 15_000)

    funding = FinancialPlanning::GoalFunding.new(family, goals: Goal.active_prepared_for(family))

    assert_equal 2, funding.rows.size
    # The account saved 10,000/month; each goal owns half of it, and the
    # household total must count that saving once rather than twice.
    assert_in_delta 5_000, funding.rows.first.pace, 0.01
    assert_in_delta 5_000, funding.rows.second.pace, 0.01
    assert_in_delta 10_000, funding.total_pace, 0.01
  end

  test "an unallocated link takes the remainder after the other goal's earmark" do
    family = families(:empty)
    account = family.accounts.create!(
      name: "Shared savings", currency: "USD", balance: 30_000, accountable: Depository.new
    )
    create_transaction(account: account, amount: -30_000, date: 30.days.ago.to_date)
    create_real_goal(family, "Earmarked", account, 10_000)
    create_real_goal(family, "Whole remainder", account, nil)

    funding = FinancialPlanning::GoalFunding.new(family, goals: Goal.active_prepared_for(family))

    assert_in_delta 10_000, funding.total_pace, 0.01
    paces = funding.rows.map(&:pace).sort
    assert_in_delta 3_333.33, paces.first, 0.01
    assert_in_delta 6_666.67, paces.last, 0.01
  end

  test "excludes another member's private linked account from pace and balances" do
    visible_account = @family.accounts.create!(
      family: @family, owner: @user, accountable: Depository.new,
      name: "Visible Savings", currency: "USD", balance: 1_000
    )
    private_account = @family.accounts.create!(
      family: @family, owner: users(:family_member), accountable: Depository.new,
      name: "Private Savings", currency: "USD", balance: 9_000
    )
    create_transaction(account: visible_account, amount: -30_000, date: 30.days.ago.to_date)
    create_transaction(account: private_account, amount: 30_000, date: 30.days.ago.to_date)
    goal = @family.goals.create!(
      name: "Privacy Goal", target_amount: 12_000,
      target_date: 12.months.from_now.to_date, currency: "USD"
    ) do |g|
      g.goal_accounts.build(account: visible_account)
      g.goal_accounts.build(account: private_account)
    end

    unscoped = Goal.active_prepared_for(@family).find { |candidate| candidate.id == goal.id }
    scoped = Goal.active_prepared_for(@family, viewer: @user).find { |candidate| candidate.id == goal.id }
    assert_in_delta 10_000, unscoped.current_balance.to_f, 0.01
    assert_in_delta 1_000, scoped.current_balance.to_f, 0.01

    funding = FinancialPlanning::GoalFunding.new(@family, user: @user, goals: [ goal ])

    assert_equal 1, funding.rows.size
    assert_in_delta 10_000, funding.rows.first.pace, 0.01
    assert_in_delta 10_000, funding.total_pace, 0.01
  end

  private
    def create_real_goal(family, name, account, allocated_amount)
      family.goals.create!(
        name: name,
        target_amount: 20_000,
        currency: "USD",
        target_date: 4.months.from_now.to_date
      ) { |goal| goal.goal_accounts.build(account: account, allocated_amount: allocated_amount) }
    end

    def build_funding
      FinancialPlanning::GoalFunding.new(@family, user: @user)
    end

    def stub_goals(goals)
      Goal.stubs(:active_prepared_for).returns(goals)
    end

    def fake_goal(required:, pace:, behind:, priority: "medium", target_date: Date.current + 1.year, paused: false, maintained: false)
      goal = Goal.new(name: "Goal", target_amount: 1200, currency: @family.currency)
      goal.stubs(:priority).returns(priority)
      goal.stubs(:target_date).returns(target_date)
      goal.stubs(:monthly_target_amount).returns(BigDecimal(required.to_s))
      goal.stubs(:inflation_adjusted_monthly_target_amount).returns(BigDecimal(required.to_s))
      goal.stubs(:inflation_pct).returns(nil)
      goal.stubs(:earmark_pace).returns(BigDecimal(pace.to_s))
      goal.stubs(:behind_pace?).returns(behind)
      goal.stubs(:paused?).returns(paused)
      goal.stubs(:maintained?).returns(maintained)
      goal
    end
end
