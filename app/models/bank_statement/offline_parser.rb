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
        bank_key: format.bank_key,
        format: format.key,
        account_last4: account_last4(text),
        account_last3: account_last3(text),
        transactions: transactions.map do |transaction|
          {
            "date" => transaction.date.iso8601,
            "name" => transaction.name,
            "amount" => transaction.amount.to_s("F"),
            "reference" => transaction.reference,
            "notes" => transaction.reference,
            "balance" => transaction.balance&.to_s("F")
          }
        end
      }
    rescue PDF::Reader::EncryptedPDFError => error
      raise Pdf::Decryptor::InvalidPassword, error.message
    end

    # AU-style statements print the full account number on the first page, often
    # as "Account Number: ...". Taking the first one (document order) keeps the
    # statement's own account ahead of any later "Beneficiary A/c No" line, so
    # the existing mailbox last-4 mapping chooses the right Sure account.
    def self.account_last4(text)
      matches = text.scan(/(?:account\s*(?:number|no\.?)|a\/c\s*(?:number|no\.?))[^\n]{0,40}?(\d{4,})/i).flatten
      matches.filter_map { |number| number[-4..] }.first
    end

    # AU masks all but the last three digits in the statement body, for example
    # "(XXXXXXXXXXXXX996)". Three digits are only used to narrow an existing
    # last-four mapping, never to invent one.
    def self.account_last3(text)
      matches = text.scan(/\(X{5,}(\d{3,4})\)/i).flatten
      matches.first
    end
  end
end
