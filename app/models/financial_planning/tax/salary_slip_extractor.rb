# frozen_string_literal: true

module FinancialPlanning
  module Tax
    # Reads a salary slip PDF into the calculator fields. Text PDFs are parsed
    # locally first; only if that finds no usable amounts does it ask the
    # configured LLM provider, and only when one is available. The owner can
    # always correct every field on the calculator form afterwards.
    class SalarySlipExtractor
      Error = Class.new(StandardError)

      FIELDS = {
        basic_salary: /basic(?:\s*(?:salary|pay))?/i,
        hra_received: /(?:hra|house\s*rent\s*allowance)/i,
        dearness_allowance: /(?:dearness\s*allowance|\bda\b)/i,
        gross_salary: /gross\s*(?:earnings|salary|pay)/i,
        tds_paid: /(?:tds|income\s*tax|tax\s*deducted)/i,
        deductions_80c: /(?:provident\s*fund|\bpf\b)/i
      }.freeze

      def initialize(profile)
        @profile = profile
      end

      def call
        text = Pdf::TextExtractor.pages(@profile.salary_slip.download).join("\n")
        fields = self.class.parse_text(text)
        fields = merge_ai_fields(fields, text) if fields[:gross_salary].blank?
        raise Error, "Could not read salary amounts from this salary slip." if fields.values.all?(&:blank?)

        fields
      end

      # Kept public so the local mapping can be tested without a PDF or a
      # provider. Returns only fields that were actually found.
      def self.parse_text(text)
        fields = {}
        FIELDS.each do |field, pattern|
          amount = amount_after_label(text, pattern)
          fields[field] = amount if amount
        end
        fields
      end

      private
        def merge_ai_fields(fields, text)
          provider = Provider::Registry.preferred_llm_provider
          return fields unless provider

          response = provider.chat_response(
            prompt(text),
            model: provider.class.effective_model,
            family: @profile.family
          )
          return fields unless response.success?

          raw = response.data.messages.reverse.map(&:output_text).compact.join("\n")
          parsed = JSON.parse(strip_fences(raw))
          parsed.each_with_object(fields) do |(key, value), merged|
            next unless FIELDS.key?(key.to_sym)
            next if value.blank?
            next if merged[key.to_sym].present?

            amount = normalize_amount(value)
            merged[key.to_sym] = amount.to_s("F") if amount
          end
        rescue JSON::ParserError, Provider::Error => error
          Rails.logger.warn("Salary slip AI fallback skipped: #{error.class}: #{error.message}")
          fields
        end

        def prompt(text)
          <<~PROMPT
            Extract salary amounts from this Indian salary slip. Return only a JSON object with these keys, all values as numbers in rupees (no currency symbols):
            basic_salary, hra_received, dearness_allowance, gross_salary, tds_paid, deductions_80c (employee provident fund).
            Use null when a value is not printed. Do not invent amounts.
            Slip text:
            #{text[0, 20_000]}
          PROMPT
        end

        def normalize_amount(value)
          text = value.to_s.delete("₹,").strip
          return nil if text.blank?

          BigDecimal(text)
        rescue ArgumentError
          nil
        end

        def strip_fences(raw)
          raw.to_s.sub(/\A\s*\x60\x60\x60(?:json)?\s*/i, "").sub(/\s*\x60\x60\x60\s*\z/, "")
        end

        def self.amount_after_label(text, pattern)
          match = text.match(/#{pattern}[^\n\d]{0,40}?([\d][\d,]*(?:\.\d{1,2})?)/i)
          return nil unless match

          value = match[1].delete(",").to_d
          value.positive? ? value.to_s("F") : nil
        end
    end
  end
end
