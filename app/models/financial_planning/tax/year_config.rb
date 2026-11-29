# frozen_string_literal: true

module FinancialPlanning
  module Tax
    # Reads one financial year's rates from config/tax/india/*.yml. Rates are
    # data so a Budget change is a YAML edit, not a code change. Unknown years
    # raise rather than silently falling back to old numbers.
    class YearConfig
      UnknownFinancialYear = Class.new(StandardError)

      AVAILABLE_YEARS = %w[2025-26 2026-27].freeze

      class << self
        def for(financial_year)
          year = financial_year.to_s
          path = Rails.root.join("config/tax/india", "#{year}.yml")
          raise UnknownFinancialYear, year unless AVAILABLE_YEARS.include?(year) && path.exist?

          new(year, YAML.safe_load_file(path, permitted_classes: [ BigDecimal, Date ]))
        end

        def available_years
          AVAILABLE_YEARS
        end

        # Indian financial year runs April-March. Use the latest configured
        # year when the calendar has moved past the bundled tax rules.
        def current_financial_year
          start_year = Date.current.month >= 4 ? Date.current.year : Date.current.year - 1
          candidate = "#{start_year}-#{format("%02d", (start_year + 1) % 100)}"
          AVAILABLE_YEARS.include?(candidate) ? candidate : AVAILABLE_YEARS.last
        end
      end

      attr_reader :financial_year, :label, :law, :verified_on, :data

      def initialize(financial_year, data)
        @financial_year = financial_year
        @data = data
        @label = data.fetch("label")
        @law = data.fetch("law")
        @verified_on = data.fetch("verified_on")
      end

      def standard_deduction(regime)
        decimal(data.dig("standard_deduction", "#{regime}_regime"))
      end

      def slabs(regime:, age_band: :below_60)
        key = regime == :new ? data["new_regime_slabs"] : data.dig("old_regime_slabs", age_band.to_s)
        Array(key).map { |slab| { up_to: slab["up_to"] && decimal(slab["up_to"]), rate: decimal(slab["rate"]) } }
      end

      def rebate(regime)
        config = data.dig("rebate_87a", "#{regime}_regime") || {}
        {
          max: decimal(config["max"]),
          income_ceiling: decimal(config["income_ceiling"]),
          marginal_relief: config["marginal_relief"] == true
        }
      end

      def surcharge_bands(regime)
        Array(data.dig("surcharge", "#{regime}_regime")).map do |band|
          { over: decimal(band["over"]), rate: decimal(band["rate"]) }
        end
      end

      def special_surcharge_cap
        decimal(data.dig("surcharge", "special_rate_cap"))
      end

      def cess
        decimal(data["cess"])
      end

      def capital_gains(key)
        data.dig("capital_gains", key.to_s) || {}
      end

      def deduction_limit(*keys)
        value = data.dig("deduction_limits", *keys.map(&:to_s))
        value.is_a?(Hash) ? value : decimal(value)
      end

      private
        def decimal(value)
          BigDecimal(value.to_s)
        end
    end
  end
end
