# frozen_string_literal: true

module BankStatement
  # Offline statement parsing entry point. Extracts positioned text, picks the
  # bank's format, and returns import-ready transactions. Returns nil when no
  # format matches or no rows could be read, so the caller can fall back to the
  # AI path for an unknown bank.
  class OfflineParser
    def self.parse(content, password:, sender: nil, subject: nil)
      text = Pdf::TextExtractor.pages(content, password: password).join("\n")
      format = BankStatement::Formats.for(sender: sender, subject: subject, text: text)
      return nil unless format
      return nil if format == BankStatement::Formats::GenericIndianBank && !format.detect(sender: sender, subject: subject, text: text)

      rows = Pdf::TextTable.rows(content, password: password)
      transactions = TableParser.new(rows, format: format).transactions
      return nil if transactions.empty?

      {
        bank: format.display_name,
        format: format.key,
        transactions: transactions.map do |transaction|
          {
            "date" => transaction.date.iso8601,
            "name" => transaction.name,
            "amount" => transaction.amount.to_s("F"),
            "reference" => transaction.reference,
            "balance" => transaction.balance&.to_s("F")
          }
        end
      }
    end
  end
end
