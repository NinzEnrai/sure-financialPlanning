require "test_helper"

class BankStatement::TableParserTest < ActiveSupport::TestCase
  Format = Class.new(BankStatement::Formats::Base) do
    class << self
      def column_aliases
        {
          date: /\ADate\z/i,
          description: /\AParticulars\z/i,
          reference: /\ARef\z/i,
          debit: /\AWithdrawal\z/i,
          credit: /\ADeposit\z/i,
          balance: /\ABalance\z/i
        }
      end

      def date_formats = [ "%d-%m-%Y", "%d-%m-%y" ]
    end
  end

  test "reads debit and credit rows from positioned cells" do
    rows = [
      row(100, [ [ 10, "Date" ], [ 100, "Particulars" ], [ 300, "Withdrawal" ], [ 400, "Deposit" ], [ 500, "Balance" ] ]),
      row(90, [ [ 10, "05-11-2026" ], [ 100, "UPI/SWIGGY" ], [ 300, "1,250.00" ], [ 500, "24,500.75" ] ]),
      row(80, [ [ 10, "06-11-2026" ], [ 100, "SALARY" ], [ 400, "5,000.00" ], [ 500, "29,500.75" ] ])
    ]

    transactions = BankStatement::TableParser.new(rows, format: Format).transactions

    assert_equal 2, transactions.size
    assert_equal "UPI/SWIGGY", transactions.first.name
    assert_equal BigDecimal("-1250"), transactions.first.amount
    assert_equal BigDecimal("5000"), transactions.last.amount
    assert_equal Date.new(2026, 11, 5), transactions.first.date
  end

  test "parses a two-digit statement year as the current century" do
    rows = [
      row(100, [ [ 10, "Date" ], [ 100, "Particulars" ], [ 300, "Withdrawal" ], [ 500, "Balance" ] ]),
      row(90, [ [ 10, "05-11-26" ], [ 100, "SWIGGY" ], [ 300, "1,250.00" ], [ 500, "24,500.75" ] ])
    ]

    transaction = BankStatement::TableParser.new(rows, format: Format).transactions.first

    assert_equal Date.new(2026, 11, 5), transaction.date
  end

  test "keeps a negative balance but treats debit and credit amounts as magnitudes" do
    rows = [
      row(100, [ [ 10, "Date" ], [ 100, "Particulars" ], [ 300, "Withdrawal" ], [ 400, "Deposit" ], [ 500, "Balance" ] ]),
      row(90, [ [ 10, "05-11-2026" ], [ 100, "OVERDRAFT FEE" ], [ 300, "-1,250.00" ], [ 500, "-24,500.75" ] ])
    ]

    transaction = BankStatement::TableParser.new(rows, format: Format).transactions.first

    assert_equal BigDecimal("-1250"), transaction.amount
    assert_equal BigDecimal("-24500.75"), transaction.balance
  end

  test "appends a continuation line to the previous transaction" do
    rows = [
      row(100, [ [ 10, "Date" ], [ 100, "Particulars" ], [ 300, "Withdrawal" ], [ 400, "Deposit" ], [ 500, "Balance" ] ]),
      row(90, [ [ 10, "05-11-2026" ], [ 100, "UPI/SWIGGY" ], [ 300, "1,250.00" ], [ 500, "24,500.75" ] ]),
      row(85, [ [ 100, "REF 123456" ] ])
    ]

    transaction = BankStatement::TableParser.new(rows, format: Format).transactions.first

    assert_match(/REF 123456/, transaction.name)
  end

  test "AU format is detected from the sender or statement text" do
    assert BankStatement::Formats.for(sender: "estatements@aubank.in", subject: nil, text: "")
    assert BankStatement::Formats.for(sender: nil, subject: nil, text: "AU Small Finance Bank account statement")
    assert_nil BankStatement::Formats.for(sender: "someone@example.com", subject: "hello", text: "no bank here")
    assert_equal BankStatement::Formats::GenericIndianBank,
      BankStatement::Formats.for(sender: nil, subject: nil, text: "Date Particulars Withdrawal Deposit Balance")
  end

  test "AU aliases accept debit amount and transaction date headings" do
    aliases = BankStatement::Formats::AuSmallFinance.column_aliases

    assert_match aliases[:date], "Transaction Date"
    assert_match aliases[:description], "Transaction Details"
    assert_match aliases[:debit], "Debit Amount"
    assert_match aliases[:credit], "Credit Amount"
    assert_match aliases[:balance], "Closing Balance"
  end

  private
    def row(y, cells)
      Pdf::TextTable::Row.new(
        y: y,
        cells: cells.map { |x, text| Pdf::TextTable::Cell.new(x: x, text: text) }
      )
    end
end
