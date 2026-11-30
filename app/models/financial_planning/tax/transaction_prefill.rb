# frozen_string_literal: true

module FinancialPlanning
  module Tax
    # Finds tax-relevant spending from the family's real transactions by
    # category or tag name. It is a prefill helper, not proof of eligibility:
    # the owner still reviews every amount and the statutory caps apply.
    class TransactionPrefill
      Match = Data.define(:field, :amount, :count, :labels)

      RULES = {
        deductions_80c: /80c|elss|\bppf\b|provident\s*fund|\blic\b|life\s*insurance|tax\s*saving|principal\s*repayment|tuition\s*fee/i,
        deductions_80d: /80d|health\s*insurance|medical\s*insurance|mediclaim/i,
        deductions_nps: /\bnps\b|national\s*pension|80ccd/i,
        home_loan_interest: /home\s*loan\s*interest|housing\s*loan\s*interest|80ee/i,
        rent_paid: /\brent\b|house\s*rent/i,
        advance_tax_paid: /advance\s*tax|income\s*tax\s*payment|self[-\s]*assessment\s*tax/i
      }.freeze

      def initialize(family:, user:, financial_year:)
        @family = family
        @user = user
        @financial_year = financial_year
      end

      def scan
        totals = Hash.new { |hash, key| hash[key] = { amount: 0.to_d, count: 0, labels: Set.new } }

        entries.find_each do |entry|
          transaction = entry.entryable
          next unless transaction.is_a?(Transaction)
          next unless entry.amount.positive?

          labels = [ transaction.category&.name, *transaction.tags.map(&:name) ].compact
          next if labels.empty?

          amount = amount_in_family_currency(entry)
          next if amount.nil?

          RULES.each do |field, pattern|
            matched = labels.select { |label| label.match?(pattern) }
            next if matched.empty?

            totals[field][:amount] += amount
            totals[field][:count] += 1
            totals[field][:labels].merge(matched)
          end
        end

        totals.transform_values { |value| Match.new(field: nil, amount: value[:amount].round(2), count: value[:count], labels: value[:labels].to_a) }
              .transform_keys(&:to_s)
      end

      private
        attr_reader :family, :user, :financial_year

        # A ledger entry can be in another currency; summing the raw amount
        # would add, say, 500 USD as 500 rupees. Convert at the entry date and
        # skip (with a support log) only when no rate exists at all.
        def amount_in_family_currency(entry)
          return entry.amount.to_d if entry.currency == family.currency

          rate = ExchangeRate.find_or_fetch_rate(
            from: entry.currency, to: family.currency, date: entry.date
          )&.rate
          return entry.amount.to_d * rate.to_d if rate.to_d.positive?

          DebugLogEntry.capture(
            category: "tax",
            level: "warn",
            message: "Tax prefill skipped an entry with no FX rate",
            source: "FinancialPlanning::Tax::TransactionPrefill",
            family: family,
            metadata: { entry_id: entry.id, currency: entry.currency, family_currency: family.currency }
          )
          nil
        end

        def entries
          Entry.joins(:account)
               .where(accounts: { id: user.accessible_accounts.select(:id) })
               .where(date: period, excluded: false, parent_entry_id: nil)
               .where(entryable_type: "Transaction")
               .includes(entryable: [ :category, :tags ])
        end

        def period
          start_year = financial_year.to_s.split("-").first.to_i
          Date.new(start_year, 4, 1)..Date.new(start_year + 1, 3, 31)
        end
    end
  end
end
