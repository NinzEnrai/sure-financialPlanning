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

  test "the statement's own account number wins over a later beneficiary account" do
    content = synthetic_au_statement(extra_line: "Beneficiary A/c No: 999988887777")

    parsed = BankStatement::OfflineParser.parse(
      content,
      password: nil,
      sender: "estatements@aubank.in",
      subject: "AU Small Finance Bank Account Statement"
    )

    assert_not_nil parsed
    assert_equal "9012", parsed[:account_last4]
  end

  test "masked account digits use the first reference, like the full account number" do
    text = "Account: (XXXXXXXXXXXXX123)\nBeneficiary A/c No: (XXXXXXXXXXXXX996)"

    assert_equal "123", BankStatement::OfflineParser.account_last3(text)
  end

  test "parses the same statement when it is password-protected" do
    content = synthetic_au_statement(password: "secret")

    parsed = BankStatement::OfflineParser.parse(
      content,
      password: "secret",
      sender: "estatements@aubank.in",
      subject: "AU Small Finance Bank Account Statement"
    )

    assert_not_nil parsed
    assert_equal 2, parsed[:transactions].size
  end

  test "a wrong password does not silently produce rows" do
    content = synthetic_au_statement(password: "secret")

    assert_raises(Pdf::Decryptor::InvalidPassword) do
      BankStatement::OfflineParser.parse(content, password: "wrong", sender: "estatements@aubank.in")
    end
  end

  private
    def synthetic_au_statement(password: nil, extra_line: nil)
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
      canvas.text(extra_line, at: [ 40, 650 ]) if extra_line

      if password
        document.encrypt(
          algorithm: :aes, key_length: 128,
          user_password: password, owner_password: password,
          permissions: [ :print, :extract_content ]
        )
      end

      output = StringIO.new
      document.write(output)
      output.string
    end
end
