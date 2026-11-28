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

  test "does not invent a field that is not printed" do
    fields = FinancialPlanning::Tax::SalarySlipExtractor.parse_text("GROSS SALARY 1,00,000.00")

    assert_equal "100000.0", fields[:gross_salary]
    assert_nil fields[:basic_salary]
  end
end
