require "test_helper"

class FinancialPlanning::Tax::SalarySlipExtractorTest < ActiveSupport::TestCase
  test "maps common Indian salary-slip labels and amounts" do
    text = <<~TEXT
      BASIC SALARY              90,000.00
      HOUSE RENT ALLOWANCE      36,000.00
      DEARNESS ALLOWANCE         0.00
      GROSS EARNINGS           1,50,000.00
      INCOME TAX / TDS          10,000.00
      PROVIDENT FUND             1,800.00
    TEXT

    fields = FinancialPlanning::Tax::SalarySlipExtractor.parse_text(text)

    assert_equal "90000.0", fields[:basic_salary]
    assert_equal "36000.0", fields[:hra_received]
    assert_equal "150000.0", fields[:gross_salary]
    assert_equal "10000.0", fields[:tds_paid]
    assert_equal "1800.0", fields[:deductions_80c]
  end

  test "normalises a provider amount that still contains commas" do
    extractor = FinancialPlanning::Tax::SalarySlipExtractor.new(stub(salary_slip: nil))

    assert_equal 1_50_000.to_d, extractor.send(:normalize_amount, "1,50,000")
    assert_nil extractor.send(:normalize_amount, "not a number")
  end

  test "does not invent a field that is not printed" do
    fields = FinancialPlanning::Tax::SalarySlipExtractor.parse_text("GROSS SALARY 1,00,000.00")

    assert_equal "100000.0", fields[:gross_salary]
    assert_nil fields[:basic_salary]
  end
end
