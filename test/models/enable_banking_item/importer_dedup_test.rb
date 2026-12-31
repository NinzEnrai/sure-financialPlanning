require "test_helper"

class EnableBankingItem::ImporterDedupTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @enable_banking_item = EnableBankingItem.create!(
      family: @family,
      name: "Test Enable Banking",
      country_code: "AT",
      application_id: "test_app_id",
      client_certificate: "test_cert",
      session_id: "test_session",
      session_expires_at: 1.day.from_now
    )

    mock_provider = mock()
    @importer = EnableBankingItem::Importer.new(@enable_banking_item, enable_banking_provider: mock_provider)
  end

  build_transaction = lambda do |entry_reference, **overrides|
    {
      entry_reference: entry_reference,
      booking_date: "2026-02-07",
      transaction_amount: { amount: "11.65", currency: "EUR" },
      creditor: { name: "Spar" },
      status: "BOOK"
    }.merge(overrides)
  end

  dedup_cases = [
    {
      name: "removes content-level duplicates with different entry_reference IDs",
      transactions: [
        build_transaction.call("ref_aaa", transaction_id: nil,
          creditor: { name: "Spar Dankt 3418" }, credit_debit_indicator: "DBIT"),
        build_transaction.call("ref_bbb", transaction_id: nil,
          creditor: { name: "Spar Dankt 3418" }, credit_debit_indicator: "DBIT")
      ],
      expected: 1,
      first: "ref_aaa"
    },
    {
      name: "keeps transactions with different amounts",
      transactions: [
        build_transaction.call("ref_1", transaction_amount: { amount: "11.65", currency: "EUR" }),
        build_transaction.call("ref_2", transaction_amount: { amount: "23.30", currency: "EUR" })
      ],
      expected: 2
    },
    {
      name: "keeps transactions with different dates",
      transactions: [
        build_transaction.call("ref_1", booking_date: "2026-02-07"),
        build_transaction.call("ref_2", booking_date: "2026-02-08")
      ],
      expected: 2
    },
    {
      name: "keeps transactions with different creditors",
      transactions: [
        build_transaction.call("ref_1", creditor: { name: "Spar" }),
        build_transaction.call("ref_2", creditor: { name: "Lidl" })
      ],
      expected: 2
    },
    {
      name: "removes multiple duplicates from same response",
      transactions: [
        build_transaction.call("ref_1", transaction_amount: { amount: "3.00", currency: "EUR" },
          creditor: { name: "Bakery" }),
        build_transaction.call("ref_2", transaction_amount: { amount: "3.00", currency: "EUR" },
          creditor: { name: "Bakery" }),
        build_transaction.call("ref_3", transaction_amount: { amount: "3.00", currency: "EUR" },
          creditor: { name: "Bakery" })
      ],
      expected: 1,
      first: "ref_1"
    },
    {
      name: "handles string keys in transaction data",
      transactions: [
        {
          "entry_reference" => "ref_aaa",
          "booking_date" => "2026-02-07",
          "transaction_amount" => { "amount" => "11.65", "currency" => "EUR" },
          "creditor" => { "name" => "Spar" },
          "status" => "BOOK"
        },
        {
          "entry_reference" => "ref_bbb",
          "booking_date" => "2026-02-07",
          "transaction_amount" => { "amount" => "11.65", "currency" => "EUR" },
          "creditor" => { "name" => "Spar" },
          "status" => "BOOK"
        }
      ],
      expected: 1
    },
    {
      name: "differentiates by remittance_information",
      transactions: [
        build_transaction.call("ref_1", transaction_amount: { amount: "100.00", currency: "EUR" },
          creditor: { name: "Landlord" }, remittance_information: [ "Rent January" ]),
        build_transaction.call("ref_2", transaction_amount: { amount: "100.00", currency: "EUR" },
          creditor: { name: "Landlord" }, remittance_information: [ "Rent February" ])
      ],
      expected: 2
    },
    {
      name: "handles nil values in remittance_information array",
      transactions: [
        build_transaction.call("ref_aaa", remittance_information: [ nil, "Payment ref 123", nil ]),
        build_transaction.call("ref_bbb", remittance_information: [ "Payment ref 123", nil ])
      ],
      expected: 1,
      first: "ref_aaa"
    },
    {
      name: "preserves distinct transactions with same content but different transaction_ids",
      transactions: [
        build_transaction.call("ref_1", transaction_id: "txn_001", booking_date: "2026-02-09",
          transaction_amount: { amount: "1.50", currency: "EUR" }, creditor: { name: "Waschsalon" }),
        build_transaction.call("ref_2", transaction_id: "txn_002", booking_date: "2026-02-09",
          transaction_amount: { amount: "1.50", currency: "EUR" }, creditor: { name: "Waschsalon" })
      ],
      expected: 2
    },
    {
      name: "deduplicates same transaction_id even with different entry_references",
      transactions: [
        build_transaction.call("ref_aaa", transaction_id: "txn_same", booking_date: "2026-02-09",
          transaction_amount: { amount: "25.00", currency: "EUR" }, creditor: { name: "Amazon" }),
        build_transaction.call("ref_bbb", transaction_id: "txn_same", booking_date: "2026-02-09",
          transaction_amount: { amount: "25.00", currency: "EUR" }, creditor: { name: "Amazon" })
      ],
      expected: 1,
      first: "ref_aaa"
    },
    {
      name: "preserves transactions with same non-unique transaction_id but different content",
      transactions: [
        # Per Enable Banking API docs, transaction_id is not guaranteed to be unique.
        # Two transactions sharing a transaction_id but differing in content must both be kept.
        build_transaction.call("ref_1", transaction_id: "shared_tid", booking_date: "2026-02-09",
          transaction_amount: { amount: "25.00", currency: "EUR" }, creditor: { name: "Amazon" }),
        build_transaction.call("ref_2", transaction_id: "shared_tid", booking_date: "2026-02-09",
          transaction_amount: { amount: "42.00", currency: "EUR" }, creditor: { name: "Amazon" })
      ],
      expected: 2
    },
    {
      name: "deduplicates using value_date when booking_date is absent",
      transactions: [
        build_transaction.call("ref_1", transaction_id: nil,
          value_date: "2026-02-10", transaction_amount: { amount: "1.50", currency: "EUR" },
          creditor: { name: "Waschsalon" }).except(:booking_date),
        build_transaction.call("ref_2", transaction_id: nil,
          value_date: "2026-02-10", transaction_amount: { amount: "1.50", currency: "EUR" },
          creditor: { name: "Waschsalon" }).except(:booking_date)
      ],
      expected: 1,
      first: "ref_1"
    },
    {
      name: "keeps payment and same-day refund with same amount as separate transactions",
      transactions: [
        build_transaction.call("ref_payment", transaction_id: nil, booking_date: "2026-02-09",
          transaction_amount: { amount: "25.00", currency: "EUR" }, creditor: { name: "Amazon" },
          credit_debit_indicator: "DBIT"),
        build_transaction.call("ref_refund", transaction_id: nil, booking_date: "2026-02-09",
          transaction_amount: { amount: "25.00", currency: "EUR" }, creditor: { name: "Amazon" },
          credit_debit_indicator: "CRDT")
      ],
      expected: 2
    }
  ]

  dedup_cases.each do |dedup_case|
    test dedup_case[:name] do
      result = @importer.send(:deduplicate_api_transactions, dedup_case[:transactions])

      assert_equal dedup_case[:expected], result.count
      assert_equal dedup_case[:first], result.first[:entry_reference] if dedup_case[:first]
    end
  end

  test "returns empty array for empty input" do
    result = @importer.send(:deduplicate_api_transactions, [])
    assert_equal [], result
  end
end
