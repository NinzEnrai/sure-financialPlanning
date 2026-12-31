require "test_helper"

# Runs the parser against the researched fixture set so wording regressions in
# one bank are caught without hand-writing the same SMS again. The expected
# values come from test/fixtures/files/bank_alerts/README.md.
class BankAlert::ParserFixtureTest < ActiveSupport::TestCase
  test "parses an HDFC UPI debit with a balance" do
    parsed = parse_fixture("01_hdfc_sms_upi_debit.txt")

    assert_equal "hdfc", parsed.bank_key
    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("1500"), parsed.amount
    assert_equal Date.new(2026, 11, 12), parsed.occurred_on
    assert_equal "4321", parsed.account_last4
    assert_equal "swiggy@ybl", parsed.payee
    assert_equal "615223456789", parsed.reference
    assert_equal BigDecimal("24500.75"), parsed.balance_after
  end

  test "parses an HDFC salary credit with lakh grouping" do
    parsed = parse_fixture("02_hdfc_sms_salary_credit_lakh.txt")

    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("125000"), parsed.amount
    assert_equal Date.new(2026, 11, 1), parsed.occurred_on
    assert_equal "ACME TECHNOLOGIES PVT LTD", parsed.payee
  end

  test "parses an HTML HDFC card spend without mistaking the limit for the amount" do
    parsed = parse_fixture("03_hdfc_email_card_spend_html.txt")

    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("2499"), parsed.amount
    assert_equal "1234", parsed.account_last4
    assert_match(/BIGTREE/, parsed.payee)
  end

  test "parses SBI 'is debited by' wording" do
    parsed = parse_fixture("10_sbi_sms_upi_debit.txt")

    assert_equal "sbi", parsed.bank_key
    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("500"), parsed.amount
    assert_equal Date.new(2026, 11, 20), parsed.occurred_on
    assert_equal "1234", parsed.account_last4
    assert_equal "merchant@upi", parsed.payee
  end

  test "parses Axis 'Info: UPI-merchant' wording" do
    parsed = parse_fixture("12_axis_sms_inr_debit.txt")

    assert_equal "axis", parsed.bank_key
    assert_equal BigDecimal("1500"), parsed.amount
    assert_equal "Amazon", parsed.payee
  end

  test "parses Kotak 'sent ... to <VPA>'" do
    parsed = parse_fixture("14_kotak_sms_upi_sent.txt")

    assert_equal "kotak", parsed.bank_key
    assert_equal BigDecimal("800"), parsed.amount
    assert_equal "swiggy@upi", parsed.payee
  end

  test "uses the sender header when the body mentions another bank" do
    parsed = parse_fixture("17_canara_sms_rtgs_credit_lakh.txt")

    assert_equal "canara", parsed.bank_key
    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("1330614.75"), parsed.amount
    assert_equal "6785", parsed.account_last4
    assert_equal BigDecimal("2679815.88"), parsed.balance_after
  end

  test "parses an ICICI card payment email and takes the final group of a grouped mask" do
    parsed = parse_fixture("09_icici_email_card_payment_received.txt")

    assert_equal "icici", parsed.bank_key
    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("724"), parsed.amount
    assert_equal Date.new(2026, 7, 15), parsed.occurred_on
    assert_equal "6002", parsed.account_last4
  end

  test "parses an SBI NEFT credit email with a long account mask" do
    parsed = parse_fixture("11_sbi_email_neft_credit_multiline.txt")

    assert_equal "sbi", parsed.bank_key
    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("250000"), parsed.amount
    assert_equal Date.new(2026, 11, 16), parsed.occurred_on
    assert_equal "4321", parsed.account_last4
    assert_equal "123456789012", parsed.reference
    assert_equal BigDecimal("372500.75"), parsed.balance_after
  end

  test "recognises Bank of Baroda and Union Bank sender ids" do
    bob = parse_fixture("19_bob_sms_credit_inr.txt")
    union = parse_fixture("20_union_sms_mobile_banking_debit.txt")

    assert_equal "bob", bob.bank_key
    assert_equal "credit", bob.direction
    assert_equal "union", union.bank_key
    assert_equal "1234", union.account_last4
    assert_equal "123456789000", union.reference
  end

  test "parses RBL NACH autopay with a UMRN" do
    parsed = parse_fixture("23_rbl_sms_nach_autodebit.txt")

    assert_equal "rbl", parsed.bank_key
    assert_equal "debit", parsed.direction
    assert_equal "NETFLIX INDIA", parsed.payee
    assert_equal "RBLN202611050001234", parsed.reference
  end

  test "parses the short 'Dr INR' AU wording" do
    parsed = parse_fixture("24_au_sms_dr_inr_debit.txt")

    assert_equal "au", parsed.bank_key
    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("250"), parsed.amount
    assert_equal "merchant@okaxis", parsed.payee
  end

  test "parses an AU email UPI debit sent by cbsalerts" do
    parsed = parse_fixture("31_au_email_upi_debit.txt")

    assert_equal "au", parsed.bank_key
    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("113"), parsed.amount
    assert_equal Date.new(2026, 12, 29), parsed.occurred_on
    assert_equal "2996", parsed.account_last4
    assert_equal "MR KISHAN SINGH", parsed.payee
    assert_equal "672997956675", parsed.reference
    assert_equal BigDecimal("2269.43"), parsed.balance_after
  end

  test "parses an AU email merchant without a trailing UPI segment" do
    parsed = parse_fixture("32_au_email_upi_merchant.txt")

    assert_equal "au", parsed.bank_key
    assert_equal BigDecimal("25"), parsed.amount
    assert_equal "NESCAFE RESTAURANT", parsed.payee
  end

  test "parses an AU email merchant before the bank suffix" do
    parsed = parse_fixture("33_au_email_upi_bank_suffix.txt")

    assert_equal "au", parsed.bank_key
    assert_equal BigDecimal("529"), parsed.amount
    assert_equal "Bilinkit", parsed.payee
    assert_equal "636305910967", parsed.reference
    assert_equal BigDecimal("1665.43"), parsed.balance_after
  end

  test "parses an HSBC card email with a month-name date" do
    parsed = parse_fixture("25_hsbc_email_card.txt")

    assert_equal "hsbc", parsed.bank_key
    assert_equal "debit", parsed.direction
    assert_equal BigDecimal("2258.36"), parsed.amount
    assert_equal "7777", parsed.account_last4
    assert_equal "DISTRICT MOVIES", parsed.payee
  end

  test "parses a Standard Chartered NEFT credit and masked middle account" do
    parsed = parse_fixture("26_scb_sms_neft_credit.txt")

    assert_equal "sc", parsed.bank_key
    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("48796"), parsed.amount
    assert_equal "7655", parsed.account_last4
  end

  test "parses a Fi credit and keeps the VPA as the payee" do
    parsed = parse_fixture("29_fi_email_upi_credit.txt")

    assert_equal "fi", parsed.bank_key
    assert_equal "credit", parsed.direction
    assert_equal BigDecimal("1200"), parsed.amount
    assert_equal "rahul@okhdfcbank", parsed.payee
  end

  test "rejects a balance-only notification" do
    assert_raises(BankAlert::Parser::UnparseableError) do
      parse_fixture("05_hdfc_sms_balance_only.txt")
    end
  end

  test "rejects one alert carrying two transactions" do
    assert_raises(BankAlert::Parser::UnparseableError) do
      parse_fixture("08_icici_sms_multi_transaction.txt")
    end
  end

  private
    def parse_fixture(name)
      raw = file_fixture("bank_alerts/#{name}").read
      envelope, body = raw.split("\n\n", 2)
      sender = envelope[/^From:\s*(.+)$/, 1]&.strip
      received_at = envelope[/^Date:\s*(.+)$/, 1] || envelope[/^Received:\s*(.+)$/, 1]

      BankAlert::Parser.new(
        body,
        sender: sender,
        received_at: (Time.zone.parse(received_at) rescue Time.zone.parse("2026-11-28 12:00"))
      ).parse
    end
end
