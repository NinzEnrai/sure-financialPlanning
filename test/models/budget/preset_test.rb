require "test_helper"

class Budget::PresetTest < ActiveSupport::TestCase
  setup do
    @family = families(:empty)
    @budget = Budget.create!(
      family: @family,
      start_date: Date.current.beginning_of_month,
      end_date: Date.current.end_of_month,
      budgeted_spending: 3000,
      expected_income: 5000,
      currency: "USD"
    )
    @rent = Category.create!(name: "Rent preset", family: @family, color: "#111111")
    @food = Category.create!(name: "Food preset", family: @family, color: "#222222")
    @fun = Category.create!(name: "Fun preset", family: @family, color: "#333333")
    @existing = @budget.budget_categories.create!(category: @rent, budgeted_spending: 500, currency: "USD")
    @empty_food = @budget.budget_categories.create!(category: @food, budgeted_spending: 0, currency: "USD")
    @empty_fun = @budget.budget_categories.create!(category: @fun, budgeted_spending: 0, currency: "USD")

    BudgetCategory.any_instance.stubs(:avg_monthly_expense).returns(1000.to_d)
  end

  test "sets targets and fills only zero category limits" do
    result = Budget::Preset.new(@budget, key: "wealth_builder").apply!

    setting = @family.reload.planning_setting
    assert_equal 40, setting.needs_target_pct
    assert_equal 20, setting.wants_target_pct
    assert_equal 40, setting.savings_target_pct
    assert_equal 500.to_d, @existing.reload.budgeted_spending.to_d
    assert_operator @empty_food.reload.budgeted_spending.to_d, :>, 0
    assert_operator @empty_fun.reload.budgeted_spending.to_d, :>, 0
    assert_equal 2, result.filled_count
  end

  test "reads each candidate's average once" do
    BudgetCategory.any_instance.unstub(:avg_monthly_expense)
    BudgetCategory.any_instance.expects(:avg_monthly_expense).returns(1000.to_d).twice

    Budget::Preset.new(@budget, key: "balanced").apply!
  end

  test "rejects an unknown preset" do
    assert_raises(Budget::Preset::InvalidPreset) do
      Budget::Preset.new(@budget, key: "nope").apply!
    end
  end
end
