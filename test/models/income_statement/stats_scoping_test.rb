require "test_helper"

# Median/average stats must agree with the totals beside them on the dashboard:
# disabled accounts, report-excluded accounts and portfolio transfers move money
# but are not income or spending.
class IncomeStatement::StatsScopingTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @checking = @family.accounts.create! name: "Checking", currency: "USD", balance: 0, accountable: Depository.new
    @disabled = @family.accounts.create! name: "Old card", currency: "USD", balance: 0, accountable: Depository.new, status: "disabled"
    @food = @family.categories.create! name: "Food"

    create_transaction(account: @checking, amount: 100, date: Date.new(2026, 1, 5), category: @food)
    create_transaction(account: @checking, amount: 300, date: Date.new(2026, 2, 5), category: @food)

    # Would land in both monthly totals and inflate every stat if included.
    create_transaction(account: @disabled, amount: 10_000, date: Date.new(2026, 1, 5), category: @food)
    create_transaction(account: @disabled, amount: 20_000, date: Date.new(2026, 2, 5), category: @food)

    transfer = create_transaction(account: @checking, amount: 50_000, date: Date.new(2026, 1, 5), category: @food)
    transfer.entryable.update!(investment_activity_label: "Transfer")
  end

  test "family stats ignore disabled accounts and portfolio transfers" do
    expense = IncomeStatement::FamilyStats.new(@family, interval: "month").call
      .find { |row| row.classification == "expense" }

    assert_equal 200, expense.avg.to_d
    assert_equal 200, expense.median.to_d
  end

  test "category stats ignore disabled accounts and portfolio transfers" do
    expense = IncomeStatement::CategoryStats.new(@family, interval: "month").call
      .find { |row| row.category_id == @food.id && row.classification == "expense" }

    assert_equal 200, expense.avg.to_d
    assert_equal 200, expense.median.to_d
  end
end
