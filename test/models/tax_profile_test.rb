require "test_helper"

class TaxProfileTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
    @profile = @family.tax_profiles.build(user: @user)
  end

  test "accepts the two regimes or nothing" do
    @profile.regime = "flat"
    assert_not @profile.valid?
    assert_includes @profile.errors[:regime], "is not included in the list"

    TaxProfile::REGIMES.each do |regime|
      @profile.regime = regime
      assert @profile.valid?, "#{regime} should be accepted"
    end

    @profile.regime = nil
    assert @profile.valid?
  end

  test "treats a blank regime and blank deductions as unset rather than invalid" do
    @profile.regime = ""
    @profile.deductions_80c = nil

    assert @profile.valid?
    assert_nil @profile.regime
    assert_equal 0, @profile.deductions_80c
  end

  test "rejects negative deductions" do
    @profile.deductions_80c = -1

    assert_not @profile.valid?
    assert_not_empty @profile.errors[:deductions_80c]
  end

  test "sums the declared deductions" do
    @profile.update!(
      deductions_80c: 150_000,
      deductions_80d: 25_000,
      deductions_nps: 50_000,
      hra_exemption: 0,
      home_loan_interest: 200_000
    )

    assert_in_delta 425_000, @profile.total_declared_deductions, 0.01
  end

  test "includes the parents' 80D bucket in the declared total" do
    @profile.update!(deductions_80d: 25_000)
    @profile.update_calculator_inputs!("deductions_80d_parents" => "50000")

    # The card and the calculator must agree: 25,000 self + 50,000 parents.
    assert_in_delta 75_000, @profile.reload.total_declared_deductions, 0.01
  end

  test "stores calculator inputs together without losing earlier fields" do
    @profile.gross_salary = "1200000"
    @profile.basic_salary = "600000"
    @profile.save!

    @profile.reload
    assert_equal "1200000", @profile.gross_salary
    assert_equal "600000", @profile.basic_salary
    assert_equal({ "gross_salary" => "1200000", "basic_salary" => "600000" }, @profile.calculator_inputs)
  end

  test "remembers checklist items per financial year" do
    @profile.update!(financial_year: "2026-27")

    assert @profile.toggle_tax_checklist!("collect_80c", done: true)
    assert @profile.reload.tax_checklist_done?("collect_80c")
    refute @profile.tax_checklist_done?("collect_80c", "2025-26")

    @profile.toggle_tax_checklist!("collect_80c", done: false)
    refute @profile.reload.tax_checklist_done?("collect_80c")
  end

  test "cannot belong to a user from another family" do
    other = families(:empty).users.create!(
      email: "other-#{SecureRandom.hex(3)}@example.com",
      password: user_password_test,
      first_name: "Other",
      family: families(:empty)
    )

    profile = @family.tax_profiles.build(user: other)

    assert_not profile.valid?
    assert_includes profile.errors[:user], "must belong to this family"
  end
end
