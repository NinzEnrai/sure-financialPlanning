require "test_helper"

class TaxSalarySlipExtractionJobTest < ActiveJob::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
    @profile = @family.tax_profiles.create!(user: @user)
  end

  test "reads a text salary slip and writes the amounts back to the profile" do
    @profile.salary_slip.attach(
      io: StringIO.new(salary_slip_pdf),
      filename: "salary-slip.pdf",
      content_type: "application/pdf"
    )

    TaxSalarySlipExtractionJob.perform_now(@profile.id)

    @profile.reload
    assert_equal "parsed", @profile.calculator_input("salary_slip_status")
    assert_equal "150000.0", @profile.gross_salary
    assert_equal "90000.0", @profile.basic_salary
    assert_equal "10000.0", @profile.tds_paid
  end

  private
    def salary_slip_pdf
      document = HexaPDF::Document.new
      page = document.pages.add
      canvas = page.canvas
      canvas.font("Helvetica", size: 10)
      canvas.text("BASIC SALARY", at: [ 40, 760 ])
      canvas.text("90,000.00", at: [ 300, 760 ])
      canvas.text("HOUSE RENT ALLOWANCE", at: [ 40, 740 ])
      canvas.text("36,000.00", at: [ 300, 740 ])
      canvas.text("GROSS EARNINGS", at: [ 40, 720 ])
      canvas.text("1,50,000.00", at: [ 300, 720 ])
      canvas.text("INCOME TAX TDS", at: [ 40, 700 ])
      canvas.text("10,000.00", at: [ 300, 700 ])
      output = StringIO.new
      document.write(output)
      output.string
    end
end
