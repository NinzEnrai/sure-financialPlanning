require "test_helper"

class SimplefinAccountProcessorTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @item = SimplefinItem.create!(
      family: @family,
      name: "SimpleFIN",
      access_url: "https://example.com/token"
    )
  end

  balance_cases = [
    {
      name: "inverts negative balance for credit card liabilities",
      account_id: "cc_1",
      sfin_name: "Chase Credit",
      account_type: "credit",
      current_balance: BigDecimal("-123.45"),
      linked_account: :credit_card,
      expected: BigDecimal("123.45")
    },
    {
      name: "credit override preserves an ambiguous provider balance as a credit",
      account_id: "cc_credit_override",
      sfin_name: "Credit balance",
      account_type: "credit",
      current_balance: BigDecimal("-25"),
      available_balance: BigDecimal("0"),
      balance_sign_override: "credit",
      linked_account: :credit_card,
      expected: BigDecimal("-25")
    },
    {
      name: "debt override preserves an ambiguous provider balance as debt",
      account_id: "cc_debt_override",
      sfin_name: "Debt balance",
      account_type: "credit",
      current_balance: BigDecimal("-25"),
      available_balance: BigDecimal("0"),
      balance_sign_override: "debt",
      linked_account: :credit_card,
      expected: BigDecimal("25")
    },
    {
      name: "does not invert balance for asset accounts (depository)",
      account_id: "dep_1",
      sfin_name: "Checking",
      account_type: "checking",
      current_balance: BigDecimal("1000.00"),
      linked_account: :depository,
      expected: BigDecimal("1000.00")
    },
    {
      name: "inverts negative balance for loan liabilities",
      account_id: "loan_1",
      sfin_name: "Mortgage",
      account_type: "mortgage",
      current_balance: BigDecimal("-50000"),
      linked_account: :loan,
      expected: BigDecimal("50000")
    },
    {
      name: "positive provider balance (overpayment) becomes negative for credit card liabilities",
      account_id: "cc_overpay",
      sfin_name: "Chase Credit",
      account_type: "credit",
      # Provider sends positive for overpayment.
      current_balance: BigDecimal("75.00"),
      linked_account: :credit_card,
      expected: BigDecimal("-75.00")
    },
    {
      name: "liability debt with both fields negative becomes positive (you owe)",
      account_id: "cc_bofa_1",
      sfin_name: "BofA Visa",
      account_type: "credit",
      current_balance: BigDecimal("-1200"),
      available_balance: BigDecimal("-5000"),
      linked_account: :credit_card,
      expected: BigDecimal("1200")
    },
    {
      name: "liability overpayment with both fields positive becomes negative (credit)",
      account_id: "cc_bofa_2",
      sfin_name: "BofA Visa",
      account_type: "credit",
      current_balance: BigDecimal("75"),
      available_balance: BigDecimal("5000"),
      linked_account: :credit_card,
      expected: BigDecimal("-75")
    },
    {
      name: "mixed signs falls back to invert observed (balance positive, avail negative => negative)",
      account_id: "cc_chase_1",
      sfin_name: "Chase Freedom",
      account_type: "credit",
      current_balance: BigDecimal("50"),
      available_balance: BigDecimal("-5000"),
      linked_account: :credit_card,
      expected: BigDecimal("-50")
    },
    {
      name: "only available-balance present positive → negative (credit) for liability",
      account_id: "cc_chase_2",
      sfin_name: "Chase Visa",
      account_type: "credit",
      current_balance: nil,
      available_balance: BigDecimal("25"),
      linked_account: :credit_card,
      expected: BigDecimal("-25")
    },
    {
      name: "linked depository account type takes precedence over mapper-inferred liability",
      account_id: "cc_mislinked_asset",
      sfin_name: "Visa Signature",
      account_type: "credit",
      current_balance: BigDecimal("100.00"),
      available_balance: BigDecimal("5000.00"),
      linked_account: :depository,
      expected: BigDecimal("100.00") # Manual selection as depository; final should be the same.
    },
    {
      name: "linked credit card account type takes precedence over mapper-inferred liability",
      account_id: "cc_mislinked_liability",
      sfin_name: "Visa Signature",
      account_type: "credit",
      current_balance: BigDecimal("100.00"),
      available_balance: BigDecimal("5000.00"),
      linked_account: :credit_card,
      expected: BigDecimal("-100.00") # Liability has flipped sign; final should be negative.
    },
    {
      name: "dormant credit card with zero balance and negative available-balance shows zero debt",
      account_id: "cc_dormant",
      sfin_name: "Discover Card",
      account_type: "credit",
      # Should use explicit zero balance, not negative available_balance.
      current_balance: BigDecimal("0"),
      available_balance: BigDecimal("-3800"), # Credit limit reported as negative.
      linked_account: :credit_card,
      expected: BigDecimal("0")
    }
  ]

  balance_cases.each do |balance_case|
    test balance_case[:name] do
      sfin_acct = SimplefinAccount.create!(
        simplefin_item: @item,
        name: balance_case[:sfin_name],
        account_id: balance_case[:account_id],
        currency: "USD",
        account_type: balance_case[:account_type],
        current_balance: balance_case[:current_balance],
        available_balance: balance_case[:available_balance],
        balance_sign_override: balance_case[:balance_sign_override]
      )

      acct = accounts(balance_case[:linked_account])
      acct.update!(simplefin_account: sfin_acct)

      SimplefinAccount::Processor.new(sfin_acct).send(:process_account!)

      assert_equal balance_case[:expected], acct.reload.balance, balance_case[:name]
    end
  end

  # Many banks (and most mortgage feeds) report the loan principal
  # outstanding as a positive number from the bank's books. The old
  # liability path ran every Loan through OverpaymentAnalyzer +
  # normalize_liability_balance, and the latter's fallback for
  # `:unknown` classifications returned `-observed`, flipping a
  # bank-reported `+50000` into `-50000`. That bug made loans _add_ to
  # net worth instead of subtracting, so this test pins the corrected
  # behaviour.
  test "preserves positive provider balance for loan liabilities" do
    sfin_acct = SimplefinAccount.create!(
      simplefin_item: @item,
      name: "Mortgage",
      account_id: "loan_2",
      currency: "USD",
      account_type: "mortgage",
      current_balance: BigDecimal("50000")
    )

    acct = accounts(:loan)
    acct.update!(simplefin_account: sfin_acct)

    SimplefinAccount::Processor.new(sfin_acct).send(:process_account!)

    assert_equal BigDecimal("50000"), acct.reload.balance
  end
end
