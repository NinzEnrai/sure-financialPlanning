# frozen_string_literal: true

module BankStatement
  # One small class per bank layout. Adding a bank means adding a format with the
  # column names and date formats its statements use; the parser and importer do
  # not change. Detection is by sender domain first, then by a phrase in the
  # statement, so a forwarded email still works.
  module Formats
    class Base
      class << self
        def key = name.demodulize.underscore
        def bank_key = key
        def display_name = key.humanize
        def senders = []
        def text_patterns = []
        # Two-digit-year formats come last: Date.strptime parses a 2-digit year
        # with %Y as year 0026, so the parser rejects that implausible result and
        # falls through to these.
        def date_formats = [ "%d-%m-%Y", "%d/%m/%Y", "%d-%b-%Y", "%d %b %Y", "%Y-%m-%d", "%d-%m-%y", "%d/%m/%y", "%d-%b-%y", "%d %b %y" ]
        def column_aliases
          {
            date: /date|txn date|transaction date|value date/i,
            description: /particular|narration|description|details|remark/i,
            reference: /chq|cheque|ref|utr|transaction id/i,
            amount: /\bamount\b/i,
            direction: /\b(?:dr\s*\/\s*cr|cr\s*\/\s*dr|debit\s*\/\s*credit)\b/i,
            debit: /withdraw|debit|\bdr\b|paid out/i,
            credit: /deposit|credit|\bcr\b|paid in/i,
            balance: /balance|\bbal\b/i
          }
        end

        def detect(sender:, subject:, text:)
          haystack = [ sender, subject, text ].compact.join("\n")
          return true if senders.any? { |pattern| haystack.match?(pattern) }
          return true if text_patterns.any? { |pattern| haystack.match?(pattern) }

          false
        end
      end
    end

    class AuSmallFinance < Base
      class << self
        def display_name = "AU Small Finance Bank"
        def bank_key = "au"
        def senders = [ /aubank/i, /au\s*small\s*finance/i, /au\.bank\.in/i ]
        def text_patterns = [ /AU Small Finance Bank/i ]

        # AU prints separate debit and credit columns and an Indian-format
        # running balance. Keep the aliases slightly wider than the generic
        # Indian bank set because AU's header wording changes between the app,
        # net banking and the emailed e-statement.
        def column_aliases
          {
            date: /\b(?:txn|transaction|value)\s*date\b|\bdate\b/i,
            description: /particular|narration|description|transaction\s*details|remarks/i,
            reference: /chq|cheque|ref(?:erence)?|utr|transaction\s*id/i,
            amount: /\bamount\b/i,
            direction: /\b(?:dr\s*\/\s*cr|cr\s*\/\s*dr|debit\s*\/\s*credit)\b/i,
            debit: /withdraw|debit|\bdr\b|paid\s*out/i,
            credit: /deposit|credit|\bcr\b|paid\s*in/i,
            balance: /balance|\bbal\b/i
          }
        end
      end
    end

    # The common Indian bank layout (Date | Particulars | Chq/Ref | Withdrawal |
    # Deposit | Balance). Used as a fallback when no more specific format matches.
    class GenericIndianBank < Base
      class << self
        def display_name = "Indian bank"

        # The common layout is a fallback, not a bank-brand detector: accept
        # any text whose table has date and description headings. If the rows
        # cannot be read the caller still falls back to the AI path.
        def detect(sender:, subject:, text:)
          haystack = [ sender, subject, text ].compact.join("\n")
          haystack.match?(/\bdate\b/i) && haystack.match?(/particular|narration|description|details|remarks/i)
        end
      end
    end

    def self.all
      [ AuSmallFinance, GenericIndianBank ]
    end

    def self.for(sender:, subject:, text:)
      all.find { |format| format.detect(sender: sender, subject: subject, text: text) }
    end
  end
end
