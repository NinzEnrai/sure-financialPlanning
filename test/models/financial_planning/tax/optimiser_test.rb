require "test_helper"

class FinancialPlanning::Tax::OptimiserTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
    @profile = @family.tax_profiles.create!(
      user: @user,
      calculator_inputs: { "financial_year" => "2026-27" }
    )
  end

  test "shows headroom and the gap when the new regime is ahead" do
    @profile.update!(
      gross_salary: "1800000",
      basic_salary: "900000",
      deductions_80c: 150_000,
      deductions_80d: 25_000,
      deductions_nps: 50_000
    )
    result = calculator(@profile).compare

    suggestions = FinancialPlanning::Tax::Optimiser.new(profile: @profile, result: result).suggestions

    headroom = suggestions.find { |suggestion| suggestion.key.start_with?("headroom") }
    assert_not_nil headroom
    assert_operator headroom.amount, :>, 0
    assert_operator headroom.secondary_amount, :>, 0
  end

  test "warns about employer NPS when Basic and DA are known" do
    @profile.update!(gross_salary: "1800000", basic_salary: "900000", dearness_allowance: "0")
    result = calculator(@profile).compare

    suggestions = FinancialPlanning::Tax::Optimiser.new(profile: @profile, result: result).suggestions

    assert suggestions.any? { |suggestion| suggestion.key == "employer_nps" }
  end

  private
    def calculator(profile)
      FinancialPlanning::Tax::Calculator.new(
        financial_year: profile.financial_year,
        input: {
          gross_salary: profile.gross_salary,
          basic_salary: profile.basic_salary,
          hra_received: profile.hra_received,
          rent_paid: profile.rent_paid,
          section_80c: profile.deductions_80c,
          section_80d: profile.deductions_80d,
          section_nps: profile.deductions_nps
        }
      )
    end
end
