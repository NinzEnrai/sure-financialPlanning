require "test_helper"

class FinancialPlanning::Tax::TransactionPrefillTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
    @account = accounts(:depository)
    @date = Date.new(2026, 5, 1)
  end

  test "finds tax-relevant spending by category and tag names" do
    investments = Category.create!(name: "80C Investments", family: @family, color: "#111111")
    health = Category.create!(name: "Health Insurance", family: @family, color: "#222222")
    rent = Category.create!(name: "Rent", family: @family, color: "#333333")
    nps_tag = Tag.create!(name: "NPS", family: @family)

    create_entry(investments, 1_500)
    create_entry(health, 25_000)
    create_entry(rent, 30_000)
    create_entry(nil, 50_000, tags: [ nps_tag ])

    matches = FinancialPlanning::Tax::TransactionPrefill.new(
      family: @family, user: @user, financial_year: "2026-27"
    ).scan

    assert_equal 1_500.to_d, matches.fetch("deductions_80c").amount
    assert_equal 25_000.to_d, matches.fetch("deductions_80d").amount
    assert_equal 30_000.to_d, matches.fetch("rent_paid").amount
    assert_equal 50_000.to_d, matches.fetch("deductions_nps").amount
  end

  test "converts foreign-currency spending into the family currency" do
    category = Category.create!(name: "80C Foreign", family: @family, color: "#555555")
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: @date, rate: 2)
    Entry.create!(
      account: @account,
      entryable: Transaction.create!(category: category),
      date: @date,
      name: "Foreign ELSS",
      amount: 500,
      currency: "EUR"
    )

    matches = FinancialPlanning::Tax::TransactionPrefill.new(
      family: @family, user: @user, financial_year: "2026-27"
    ).scan

    # EUR 500 at 2.0 is USD 1,000, not USD 500.
    assert_equal 1_000.to_d, matches.fetch("deductions_80c").amount
  end

  test "ignores transactions outside the financial year" do
    rent = Category.create!(name: "Rent outside year", family: @family, color: "#444444")
    create_entry(rent, 10_000, date: Date.new(2025, 5, 1))

    matches = FinancialPlanning::Tax::TransactionPrefill.new(
      family: @family, user: @user, financial_year: "2026-27"
    ).scan

    assert_not matches.key?("rent_paid")
  end

  private
    def create_entry(category, amount, date: @date, tags: [])
      Entry.create!(
        account: @account,
        entryable: Transaction.create!(category: category, tags: tags),
        date: date,
        name: "Tax prefill",
        amount: amount,
        currency: "USD"
      )
    end
end
