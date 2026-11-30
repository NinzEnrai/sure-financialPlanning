require "test_helper"

class FinancialPlanning::Tax::CalculatorTest < ActiveSupport::TestCase
  test "12 lakh salary is nil tax in the new regime and 1,63,800 in the old" do
    result = calculate(gross_salary: 12_00_000)

    assert_equal 0, result[:new][:total_tax].to_i
    assert_equal 163_800, result[:old][:total_tax].to_i
    assert_equal :new, result[:better_regime]
  end

  test "25 lakh salary matches the researched worked example" do
    result = calculate(gross_salary: 25_00_000)

    assert_equal 319_800, result[:new][:total_tax].to_i
    assert_equal 569_400, result[:old][:total_tax].to_i
  end

  test "salary plus listed-equity gains matches the worked example" do
    result = calculate(gross_salary: 15_00_000, stcg_equity: 1_00_000, ltcg_equity: 5_00_000)

    assert_equal 167_050, result[:new][:total_tax].to_i
    assert_equal 326_950, result[:old][:total_tax].to_i
  end

  test "shows the marginal slab separately from the effective rate" do
    result = calculate(gross_salary: 25_00_000)

    assert_equal 30, result[:new][:marginal_rate].to_i
    assert_operator result[:new][:effective_rate], :<, 14
  end

  test "new-regime marginal relief at 12.8 lakh and 13 lakh" do
    assert_equal 5_200, calculate(gross_salary: 12_80_000)[:new][:total_tax].to_i
    assert_equal 26_000, calculate(gross_salary: 13_00_000)[:new][:total_tax].to_i
  end

  test "surcharge marginal relief includes tax on special-rate gains" do
    result = calculate(gross_salary: 48_00_000, ltcg_equity: 5_00_000)

    # At the 50 lakh threshold the tax includes the LTCG tax; leaving it out
    # understated the tax on the threshold and over-relieved the surcharge.
    # Full LTCG counts in total income; the surcharge is 10% of the tax on
    # normal income plus STCG, with only the LTCG slice capped at 15%.
    assert_equal 104_437, result[:new][:surcharge].to_i
    assert_equal 1_194_770, result[:new][:total_tax].to_i
  end

  test "surcharge worked examples at 50 and 50.75 lakh" do
    assert_equal 1_099_800, calculate(gross_salary: 50_00_000)[:new][:total_tax].to_i
    assert_equal 1_123_200, calculate(gross_salary: 50_75_000)[:new][:total_tax].to_i
  end

  test "HRA exemption is the smallest of the three limbs" do
    result = calculate(
      gross_salary: 18_00_000,
      basic_salary: 9_00_000,
      hra_received: 3_60_000,
      rent_paid: 4_20_000,
      metro: true
    )

    assert_equal 330_000.to_d, result[:hra][:exemption]
    assert_equal :rent_minus_10_percent, result[:hra][:limiting_factor]
  end

  test "uses the declared HRA exemption when there are no salary and rent inputs" do
    result = calculate(gross_salary: 18_00_000, declared_hra_exemption: 2_00_000)

    assert_equal 200_000.to_d, result[:hra][:exemption]
    assert_equal :declared, result[:hra][:limiting_factor]
    assert_equal 200_000.to_d, result[:old][:hra_exemption]
    assert_equal 0.to_d, result[:new][:hra_exemption]
  end

  test "a declared HRA exemption is capped by the limbs the user did enter" do
    result = calculate(
      gross_salary: 18_00_000,
      hra_received: 3_60_000,
      rent_paid: 4_20_000,
      declared_hra_exemption: 5_00_000
    )

    # Basic + DA is missing so the statutory calculation cannot run, but the
    # exemption can never exceed the HRA actually received.
    assert_equal 360_000.to_d, result[:hra][:exemption]
    assert_equal :declared, result[:hra][:limiting_factor]
  end

  test "no HRA-needs-basic warning when the declared exemption is used" do
    result = calculate(gross_salary: 18_00_000, hra_received: 3_60_000, declared_hra_exemption: 2_00_000)

    assert_not_includes result[:warnings], "hra_needs_basic"
  end

  test "the statutory HRA calculation wins over the declared figure" do
    result = calculate(
      gross_salary: 18_00_000,
      basic_salary: 9_00_000,
      hra_received: 3_60_000,
      rent_paid: 4_20_000,
      metro: true,
      declared_hra_exemption: 5_00_000
    )

    assert_equal 330_000.to_d, result[:hra][:exemption]
    assert_equal :rent_minus_10_percent, result[:hra][:limiting_factor]
  end

  test "80D keeps the self and parents buckets separate" do
    result = calculate(gross_salary: 12_00_000, section_80d: 25_000, section_80d_parents: 25_000)

    detail = result[:old][:deductions][:detail]
    assert_equal 25_000.to_d, detail[:section_80d]
    assert_equal 25_000.to_d, detail[:section_80d_parents]
    assert_equal 50_000.to_d, result[:old][:deductions][:total]
  end

  test "80D caps each bucket at its own age-based limit" do
    result = calculate(
      gross_salary: 12_00_000,
      age_band: "age_60_79",
      section_80d: 60_000,
      parents_senior: true,
      section_80d_parents: 60_000
    )

    detail = result[:old][:deductions][:detail]
    assert_equal 50_000.to_d, detail[:section_80d]
    assert_equal 50_000.to_d, detail[:section_80d_parents]
  end

  test "80D below-60 caps are 25,000 each" do
    result = calculate(gross_salary: 12_00_000, section_80d: 60_000, section_80d_parents: 60_000)

    detail = result[:old][:deductions][:detail]
    assert_equal 25_000.to_d, detail[:section_80d]
    assert_equal 25_000.to_d, detail[:section_80d_parents]
  end

  test "section 44ADA treats half of professional receipts as income" do
    result = calculate(professional_receipts: 20_00_000)

    assert_equal 10_00_000.to_d, result[:new][:business_income]
  end

  test "TDS and advance tax reduce the balance due" do
    result = calculate(gross_salary: 12_00_000, tds_paid: 20_000, advance_tax_paid: 5_000)

    assert_equal(-25_000, result[:new][:balance_due].to_i)
  end

  test "break-even deductions at 18 lakh are about 6.42 lakh" do
    result = calculate(gross_salary: 18_00_000)

    assert_equal 642_000, result[:break_even][:required_total_deductions].to_i
  end

  test "an unknown age band falls back to below 60 rather than zero tax" do
    result = FinancialPlanning::Tax::Calculator.new(
      financial_year: "2026-27",
      input: { gross_salary: 25_00_000, age_band: "not_a_band" }
    ).compare

    assert_operator result[:old][:total_tax], :>, 0
  end

  test "44ADA above the 75 lakh cap uses full receipts and warns" do
    result = calculate(professional_receipts: 1_00_00_000)

    assert_equal 1_00_00_000.to_d, result[:new][:business_income]
    assert_includes result[:warnings], "presumptive_cap"
  end

  test "44ADA deemed income is added to other business income" do
    result = calculate(professional_receipts: 10_00_000, business_income: 3_00_000)

    # 10,00,000 deemed at 50% plus the 3,00,000 entered separately.
    assert_equal 8_00_000.to_d, result[:new][:business_income]
  end

  test "44ADA at the 75 lakh cap still gets the 50% deemed rate" do
    result = calculate(professional_receipts: 75_00_000)

    assert_equal 37_50_000.to_d, result[:new][:business_income]
    assert_not_includes result[:warnings], "presumptive_cap"
  end

  test "an unknown financial year is rejected" do
    assert_raises(FinancialPlanning::Tax::YearConfig::UnknownFinancialYear) do
      FinancialPlanning::Tax::Calculator.new(financial_year: "2030-31", input: { gross_salary: 1 }).compare
    end
  end

  private
    def calculate(input)
      FinancialPlanning::Tax::Calculator.new(financial_year: "2026-27", input: input).compare
    end
end
