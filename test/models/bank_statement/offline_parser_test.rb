require "test_helper"

class BankStatement::OfflineParserTest < ActiveSupport::TestCase
  test "parses an AU-layout statement without any AI provider" do
    content = synthetic_au_statement

    parsed = BankStatement::OfflineParser.parse(
      content,
      password: nil,
      sender: "estatements@aubank.in",
      subject: "AU Small Finance Bank Account Statement"
    )

    assert_not_nil parsed
    assert_equal "AU Small Finance Bank", parsed[:bank]
    assert_equal "9012", parsed[:account_last4]
    assert_equal 2, parsed[:transactions].size

    debit = parsed[:transactions].find { |transaction| transaction["amount"].to_d.negative? }
    credit = parsed[:transactions].find { |transaction| transaction["amount"].to_d.positive? }

    assert_equal "SWIGGY", debit["name"]
    assert_equal BigDecimal("-1250"), debit["amount"].to_d
    assert_equal "SALARY", credit["name"]
    assert_equal BigDecimal("5000"), credit["amount"].to_d
  end

  private
    def synthetic_au_statement
      document = HexaPDF::Document.new
      page = document.pages.add
      canvas = page.canvas
      canvas.font("Helvetica", size: 8)

      canvas.text("AU Small Finance Bank", at: [ 40, 780 ])
      canvas.text("Account Number: 123456789012", at: [ 40, 765 ])

      # Column positions matter: Pdf::TextTable reads x coordinates, not spaces.
      canvas.text("Date", at: [ 40, 730 ])
      canvas.text("Particulars", at: [ 100, 730 ])
      canvas.text("Withdrawal", at: [ 390, 730 ])
      canvas.text("Deposit", at: [ 470, 730 ])
      canvas.text("Balance", at: [ 540, 730 ])

      canvas.text("05-11-2026", at: [ 40, 700 ])
      canvas.text("SWIGGY", at: [ 100, 700 ])
      canvas.text("1,250.00", at: [ 390, 700 ])
      canvas.text("24,500.75", at: [ 540, 700 ])

      canvas.text("06-11-2026", at: [ 40, 680 ])
      canvas.text("SALARY", at: [ 100, 680 ])
      canvas.text("5,000.00", at: [ 470, 680 ])
      canvas.text("29,500.75", at: [ 540, 680 ])

      output = StringIO.new
      document.write(output)
      output.string
    end
end
