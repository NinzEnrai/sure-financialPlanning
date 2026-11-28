require "test_helper"

class Budget::FlexViewTest < ActiveSupport::TestCase
  setup do
    @family = families(:empty)
    @user = users(:family_admin)
    @account = Account.create!(
      family: @family,
      accountable: Depository.new,
      name: "Flex test account",
      status: "active",
      currency: "USD",
      balance: 0
    )
    @budget = Budget.create!(
      family: @family,
      start_date: Date.current.beginning_of_month,
      end_date: Date.current.end_of_month,
      budgeted_spending: 3000,
      expected_income: 5000,
      currency: "USD"
    )

    @rent = Category.create!(name: "Rent", family: @family, color: "#111111")
    @shopping = Category.create!(name: "Shopping", family: @family, color: "#222222")
    @travel = Category.create!(name: "Travel", family: @family, color: "#333333")
  end

  test "left to spend is the budget figure, not recomputed from groups" do
    view = Budget::FlexView.new(@budget, user: @user)

    assert_equal @budget.available_to_spend.to_d, view.left_to_spend
  end

  test "counts a parent category once and puts uncategorized spending in flexible" do
    restaurant = Category.create!(name: "Restaurants", parent: @shopping, family: @family, color: "#444444")
    @budget.budget_categories.create!(category: @shopping, budgeted_spending: 1000, currency: "USD")
    @budget.budget_categories.create!(category: restaurant, budgeted_spending: 500, currency: "USD")
    @budget.budget_categories.create!(category: @rent, budgeted_spending: 2000, currency: "USD")

    create_entry(@shopping, 600)
    create_entry(restaurant, 300)
    create_entry(nil, 150)

    view = Budget::FlexView.new(@budget, user: @user)
    flexible = view.groups.find { |group| group.key == "flexible" }
    fixed = view.groups.find { |group| group.key == "fixed" }

    shopping_item = flexible.items.find { |item| item.category == @shopping }
    assert_equal 900.to_d, shopping_item.spent
    assert_equal 1000.to_d, shopping_item.budgeted
    assert_nil flexible.items.find { |item| item.category == restaurant }

    uncategorized = flexible.items.find { |item| item.category.nil? }
    assert_equal 150.to_d, uncategorized.spent
    assert_equal 2000.to_d, fixed.budgeted
  end

  test "defaults rent to fixed, shopping to flexible and travel to non-monthly" do
    @budget.budget_categories.create!(category: @rent, budgeted_spending: 100, currency: "USD")
    @budget.budget_categories.create!(category: @shopping, budgeted_spending: 100, currency: "USD")
    @budget.budget_categories.create!(category: @travel, budgeted_spending: 100, currency: "USD")

    view = Budget::FlexView.new(@budget, user: @user)

    assert_equal "fixed", view.groups.find { |group| group.key == "fixed" }.items.first.bucket
    assert_equal "flexible", view.groups.find { |group| group.key == "flexible" }.items.first.bucket
    assert_equal "non_monthly", view.groups.find { |group| group.key == "non_monthly" }.items.first.bucket
  end

  test "uses the member's bucket override" do
    @budget.budget_categories.create!(category: @shopping, budgeted_spending: 100, currency: "USD")
    @user.update_budget_flex_bucket(@shopping.id, "fixed")

    view = Budget::FlexView.new(@budget, user: @user)

    assert_equal "fixed", view.groups.find { |group| group.key == "fixed" }.items.first.bucket
  end

  private
    def create_entry(category, amount)
      Entry.create!(
        account: @account,
        entryable: Transaction.new(category: category),
        date: Date.current.beginning_of_month + 1.day,
        name: "Flex transaction",
        amount: amount,
        currency: "USD"
      )
    end
end
