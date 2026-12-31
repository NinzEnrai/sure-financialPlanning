require "test_helper"

class BankAlert::ParserTest < ActiveSupport::TestCase
  RECEIVED_AT = Time.zone.parse("2026-11-28 12:00:00")

  test "parses an HDFC UPI debit alert" do
    parsed = parse(
      "Rs. 1,250.00 has been debited from your A/c XX1234 on 28-11-26 to swiggy@ybl (UPI Ref 123456789012). Avl Bal: Rs. 2,48,750.00",
      sender: "AD-HDFCBK"
    )

    assert_equal "hdfc", parsed.bank_key
    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("1250"), parsed.amount
    assert_equal Date.new(2026, 11, 28), parsed.occurred_on
    assert_equal "1234", parsed.account_last4
    assert_equal "swiggy@ybl", parsed.payee
    assert_equal "123456789012", parsed.reference
    assert_equal BigDecimal("248750"), parsed.balance_after
    assert_equal "INR", parsed.currency
  end

  test "identifies AU from the cbsalerts sender domain without an AU body prefix" do
    parsed = parse(
      "Your A/C X1234 has been debited by INR 10.00 on 29-12-2026. Available Balance: INR 50.00",
      sender: "cbsalerts@au.bank.in"
    )

    assert_equal "au", parsed.bank_key
  end

  test "keeps an overdraft balance negative" do
    parsed = parse(
      "Rs. 1,250.00 has been debited from your A/c XX1234 on 28-11-26 to swiggy@ybl. Avl Bal: Rs. -2,48,750.00",
      sender: "AD-HDFCBK"
    )

    assert_equal BigDecimal("-248750"), parsed.balance_after
  end

  test "does not mistake a merchant word for the balance label" do
    parsed = parse(
      "Rs. 500.00 has been debited from your A/c XX1234 on 28-11-26 to Global 500 restaurant. Avl Bal: Rs. 100.00",
      sender: "AD-HDFCBK"
    )

    assert_equal BigDecimal("100"), parsed.balance_after
  end

  test "prefers the available balance over a later minimum balance footer" do
    parsed = parse(
      "Rs. 500.00 debited from A/c XX1234 on 28-11-26. Avl Bal: Rs. 100.00. Minimum Balance: Rs. 500.00",
      sender: "AD-HDFCBK"
    )

    assert_equal BigDecimal("100"), parsed.balance_after
  end

  test "parses an overdraft balance with no colon" do
    parsed = parse(
      "Rs. 500.00 debited from A/c XX1234 on 28-11-26. Avl Bal -2,48,750.00",
      sender: "AD-HDFCBK"
    )

    assert_equal BigDecimal("-248750"), parsed.balance_after
  end

  test "parses an ICICI salary credit" do
    parsed = parse(
      "Your A/c XX5678 has been credited with INR 50,000.00 on 28-11-26 from ACME PAYROLL. Available Balance: INR 3,00,000.00",
      sender: "alerts@icicibank.com"
    )

    assert_equal "icici", parsed.bank_key
    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("50000"), parsed.amount
    assert_equal "5678", parsed.account_last4
    assert_equal "ACME PAYROLL", parsed.payee
  end

  test "parses a card debit with a merchant name" do
    parsed = parse(
      "INR 899.00 debited from A/c **9012 on 28-11-26 at Amazon India. Ref 987654321. Bal: INR 45,600.00",
      sender: "AXISBK"
    )

    assert_equal "axis", parsed.bank_key
    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("899"), parsed.amount
    assert_equal "9012", parsed.account_last4
    assert_equal "Amazon India", parsed.payee
  end

  test "keeps the debit when the alert also mentions a cashback credit" do
    parsed = parse(
      "Rs. 500.00 has been debited from your A/c XX1234 on 28-11-26 to swiggy@ybl. Cashback of Rs. 10.00 credited.",
      sender: "AD-HDFCBK"
    )

    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("500"), parsed.amount
  end

  test "parses a refund credit that mentions the original purchase" do
    parsed = parse(
      "Refund of Rs. 1,250.00 credited to your A/c XX1234 on 28-11-26 for your purchase at Amazon.",
      sender: "AD-HDFCBK"
    )

    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("1250"), parsed.amount
  end

  test "parses a cashback credit that mentions the original purchase" do
    parsed = parse(
      "Cashback of Rs. 25.00 credited to your A/c XX1234 on 28-11-26 for your purchase at BigBasket.",
      sender: "AD-HDFCBK"
    )

    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("25"), parsed.amount
  end

  test "uses the last four digits of a full account number" do
    parsed = parse(
      "Rs. 99.00 debited from A/c 1234567890 on 28-11-26 to chai@ybl",
      sender: "AD-HDFCBK"
    )

    assert_equal "7890", parsed.account_last4
  end

  test "takes the final group of a grouped masked card number" do
    parsed = parse(
      "Payment of INR 724.00 received on your card account 4001 XXXX XXXX 6002 on 15-JUL-26",
      sender: "credit_cards@icici.bank.in"
    )

    assert_equal "credit", parsed.direction
    assert_equal "6002", parsed.account_last4
  end

  test "handles masks longer than four characters" do
    parsed = parse(
      "Rs. 100.00 debited from A/c XXXXXXXX4321 on 28-11-26 to chai@ybl",
      sender: "AD-HDFCBK"
    )

    assert_equal "4321", parsed.account_last4
  end

  test "prefers the credited account over a sender account mentioned later" do
    parsed = parse(
      "INR 1,000.00 credited to XXXX6785 on 27-11-26 by NEFT, Sender A/c XXXX9108",
      sender: "VM-CANBNK-S"
    )

    assert_equal "credit", parsed.direction
    assert_equal "6785", parsed.account_last4
  end

  test "handles lakh grouping" do
    parsed = parse("Rs. 1,00,000.00 debited from A/c XX1234 on 05-11-26. Ref 111111111111.")

    assert_equal BigDecimal("100000"), parsed.amount
    assert_equal Date.new(2026, 11, 5), parsed.occurred_on
  end

  test "falls back to the received date when the alert has no date" do
    parsed = parse("Rs. 250.00 debited from A/c XX1234 to zomato@ybl")

    assert_equal RECEIVED_AT.to_date, parsed.occurred_on
  end

  test "detects the bank from the sender id rather than the body" do
    parsed = parse("Rs. 99.00 debited from A/c XX1234 on 28-11-26", sender: "AD-SBIINB")

    assert_equal "sbi", parsed.bank_key
  end

  test "refuses an alert with no debit or credit wording" do
    assert_raises(BankAlert::Parser::UnparseableError) do
      parse("Rs. 1,500.00 was processed on 28-11-26")
    end
  end

  test "refuses an alert with no amount" do
    assert_raises(BankAlert::Parser::UnparseableError) do
      parse("Your account was debited on 28-11-26")
    end
  end

  test "unknown bank falls back to the generic bank key" do
    parsed = parse("Rs. 10.00 debited from A/c XX1234 on 28-11-26")

    assert_equal "unknown", parsed.bank_key
    assert_equal "Bank", BankAlert::Parser.bank_name("unknown")
  end

  private
    def parse(text, sender: nil)
      BankAlert::Parser.new(text, sender: sender, received_at: RECEIVED_AT).parse
    end
end
