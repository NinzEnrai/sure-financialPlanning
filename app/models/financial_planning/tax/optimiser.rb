# frozen_string_literal: true

module FinancialPlanning
  module Tax
    # Turns a comparison into a short list of things the owner can still do.
    # It does not recommend investments or products: it only shows remaining
    # statutory headroom, the break-even gap, and the two commonly missed
    # employer/HRA cases so the numbers on the calculator can be improved.
    class Optimiser
      Suggestion = Data.define(:key, :amount, :secondary_amount)

      def initialize(profile:, result:)
        @profile = profile
        @result = result
        @config = YearConfig.for(profile.financial_year)
      end

      def suggestions
        list = []
        list << old_regime_suggestion if @result[:better_regime] == :old
        list << deduction_headroom_suggestion if @result[:better_regime] == :new
        list << employer_nps_suggestion
        list << hra_suggestion
        list.compact
      end

      private
        def old_regime_suggestion
          Suggestion.new(
            key: "old_ahead",
            amount: @result[:old][:total_tax] - @result[:new][:total_tax],
            secondary_amount: nil
          )
        end

        def deduction_headroom_suggestion
          gap = @result[:break_even][:gap].to_d
          headroom = remaining_headroom
          Suggestion.new(
            key: headroom >= gap ? "headroom_closes_gap" : "headroom_short",
            amount: headroom,
            secondary_amount: gap
          )
        end

        def employer_nps_suggestion
          basic_da = @profile.basic_salary.to_s.to_d + @profile.dearness_allowance.to_s.to_d
          # New regime allows 14%; the old regime's private-employee 80CCD(2)
          # cap is 10% (14% only for government employees, which we cannot
          # distinguish here, so use the conservative private cap).
          rate = if @profile.regime == "old"
            @config.deduction_limit(:section_80ccd_2, :old_private).to_d
          else
            @config.deduction_limit(:section_80ccd_2, :new_regime).to_d
          end
          cap = basic_da * rate
          used = @profile.employer_nps.to_s.to_d
          remaining = cap - used
          return nil unless remaining.positive?

          Suggestion.new(key: "employer_nps", amount: remaining, secondary_amount: nil)
        end

        def hra_suggestion
          rent = @profile.rent_paid.to_s.to_d
          return nil unless rent.positive?
          return nil if @result[:hra][:exemption].positive?

          Suggestion.new(key: "hra_needs_details", amount: nil, secondary_amount: nil)
        end

        def remaining_headroom
          [
            headroom_for(:section_80c_total, @profile.deductions_80c),
            headroom_for(self_health_limit_keys, @profile.deductions_80d),
            headroom_for(parents_health_limit_keys, @profile.deductions_80d_parents),
            headroom_for(:section_80ccd_1b, @profile.deductions_nps),
            headroom_for(:section_24b_self_occupied, @profile.home_loan_interest),
            headroom_for(savings_limit_key, @profile.section_80tta)
          ].sum
        end

        def savings_limit_key
          if %w[age_60_79 age_80_plus].include?(@profile.age_band.to_s)
            :section_80ttb
          else
            :section_80tta
          end
        end

        def self_health_limit_keys
          if %w[age_60_79 age_80_plus].include?(@profile.age_band.to_s)
            [ :section_80d, :self_senior ]
          else
            [ :section_80d, :self_below_60 ]
          end
        end

        def parents_health_limit_keys
          if ActiveModel::Type::Boolean.new.cast(@profile.parents_senior)
            [ :section_80d, :parents_senior ]
          else
            [ :section_80d, :parents_below_60 ]
          end
        end

        def headroom_for(keys, used)
          cap = @config.deduction_limit(*Array(keys))
          [ cap.to_d - used.to_s.to_d, 0.to_d ].max
        end
    end
  end
end
