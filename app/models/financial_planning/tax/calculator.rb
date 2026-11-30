# frozen_string_literal: true

module FinancialPlanning
  module Tax
    # Pure old-vs-new regime calculator for one person and one financial year.
    # It reads the year's config (rates, caps, rebates) and returns line items,
    # so the view can explain where the tax comes from instead of showing one
    # number. No database access and no tax advice: estimates only.
    class Calculator
      def initialize(financial_year:, input:)
        @config = YearConfig.for(financial_year)
        @input = normalize(input)
      end

      def compare
        new_result = estimate(:new)
        old_result = estimate(:old)
        difference = (new_result[:total_tax] - old_result[:total_tax]).abs
        better = new_result[:total_tax] <= old_result[:total_tax] ? :new : :old
        break_even = break_even(new_result, old_result)

        {
          config: { financial_year: @config.financial_year, label: @config.label, verified_on: @config.verified_on, law: @config.law },
          new: new_result,
          old: old_result,
          better_regime: better,
          savings: difference,
          break_even: break_even,
          hra: hra_result,
          warnings: warnings(new_result, old_result)
        }
      end

      private
        attr_reader :config, :input

        def normalize(raw)
          values = (raw || {}).to_h.symbolize_keys
          {
            gross_salary: dec(values[:gross_salary]),
            basic_salary: dec(values[:basic_salary]),
            dearness_allowance: dec(values[:dearness_allowance]),
            hra_received: dec(values[:hra_received]),
            rent_paid: dec(values[:rent_paid]),
            declared_hra_exemption: dec(values[:declared_hra_exemption]),
            metro: truthy?(values[:metro]),
            parents_senior: truthy?(values[:parents_senior]),
            age_band: normalize_age_band(values[:age_band]),
            resident: values.key?(:resident) ? truthy?(values[:resident]) : true,
            other_income: dec(values[:other_income]),
            professional_receipts: dec(values[:professional_receipts]),
            business_income: dec(values[:business_income]),
            stcg_equity: dec(values[:stcg_equity]),
            ltcg_equity: dec(values[:ltcg_equity]),
            tds_paid: dec(values[:tds_paid]),
            advance_tax_paid: dec(values[:advance_tax_paid]),
            deductions: {
              section_80c: dec(values[:section_80c]),
              section_80d: dec(values[:section_80d]),
              section_80d_parents: dec(values[:section_80d_parents]),
              section_nps: dec(values[:section_nps]),
              home_loan_interest: dec(values[:home_loan_interest]),
              section_80tta: dec(values[:section_80tta]),
              employer_nps: dec(values[:employer_nps]),
              other: dec(values[:other_deductions])
            }
          }
        end

        def estimate(regime)
          std = config.standard_deduction(regime)
          hra = regime == :old ? hra_result[:exemption] : 0.to_d
          salary_income = [ input[:gross_salary] - std - hra, 0 ].max
          business = business_income
          normal_before_deductions = salary_income + business + input[:other_income]
          deductions = regime == :old ? old_deductions : new_deductions
          normal_income = [ normal_before_deductions - deductions[:total], 0 ].max

          stcg = input[:stcg_equity]
          ltcg = input[:ltcg_equity]
          ltcg_exemption = config.capital_gains(:listed_equity)["exemption"].to_d
          ltcg_taxable = [ ltcg - ltcg_exemption, 0 ].max
          # Total income includes the whole LTCG; the 1.25 lakh is a rate
          # threshold for 112A, not a deduction from total income.
          special_income = stcg + ltcg
          taxable_special_income = stcg + ltcg_taxable
          total_income = normal_income + special_income

          slab = slab_tax(normal_income, regime)
          stcg_tax = stcg * config.capital_gains(:listed_equity)["stcg"].to_d
          ltcg_tax = ltcg_taxable * config.capital_gains(:listed_equity)["ltcg"].to_d
          special_tax = stcg_tax + ltcg_tax
          tax_before_rebate = slab[:tax] + special_tax
          rebate = rebate_for(regime, total_income, slab[:tax])
          after_rebate = [ tax_before_rebate - rebate, 0 ].max
          relief = marginal_relief(regime, total_income, slab[:tax], special_tax, rebate)
          after_rebate = [ after_rebate - relief, 0 ].max

          surcharge = surcharge_for(
            regime, total_income, after_rebate, slab[:tax] - rebate,
            stcg_tax: stcg_tax, ltcg_tax: ltcg_tax
          )
          cess = ((after_rebate + surcharge) * config.cess).round(2)
          total = round_to_ten(after_rebate + surcharge + cess)

          {
            regime: regime,
            age_band: input[:age_band],
            resident: input[:resident],
            gross_salary: input[:gross_salary],
            hra_exemption: hra,
            standard_deduction: std,
            salary_income: salary_income,
            business_income: business,
            other_income: input[:other_income],
            deductions: deductions,
            total_deductions: deductions[:total],
            normal_income: normal_income,
            stcg: stcg,
            ltcg: input[:ltcg_equity],
            ltcg_taxable: ltcg_taxable,
            special_income: special_income,
            taxable_special_income: taxable_special_income,
            total_income: total_income,
            slab_tax: slab[:tax],
            special_tax: special_tax,
            tax_before_rebate: tax_before_rebate,
            rebate: rebate,
            marginal_relief: relief,
            tax_after_rebate: after_rebate,
            surcharge: surcharge,
            cess: cess,
            total_tax: total,
            taxes_paid: input[:tds_paid] + input[:advance_tax_paid],
            balance_due: round_to_ten(total - input[:tds_paid] - input[:advance_tax_paid]),
            effective_rate: total_income.positive? ? (total / total_income * 100).round(2) : 0.to_d,
            marginal_rate: marginal_rate_for(normal_income, regime),
            slab_breakdown: slab[:breakdown],
            special_breakdown: special_breakdown(stcg, ltcg_taxable)
          }
        end

        def special_breakdown(stcg, ltcg_taxable)
          stcg_rate = config.capital_gains(:listed_equity)["stcg"].to_d
          ltcg_rate = config.capital_gains(:listed_equity)["ltcg"].to_d
          [
            { label: "STCG (listed equity) @ #{rate_label(stcg_rate)}", amount: stcg, rate: stcg_rate, tax: (stcg * stcg_rate).round(2) },
            { label: "LTCG (listed equity) @ #{rate_label(ltcg_rate)}", amount: ltcg_taxable, rate: ltcg_rate, tax: (ltcg_taxable * ltcg_rate).round(2) }
          ].reject { |line| line[:amount].zero? }
        end

        def rate_label(rate)
          "#{(rate * 100).to_s("F").sub(/\.0+\z/, "")}%"
        end

        def business_income
          receipts = input[:professional_receipts]
          return input[:business_income] unless receipts.positive?

          # 44ADA is only available up to 75 lakh of receipts. Above that the
          # 50% deemed rate cannot be assumed; without expense records the
          # conservative estimate uses the full receipts and warns the owner.
          deemed = receipts <= 75_00_000.to_d ? receipts * 0.5.to_d : receipts
          # Other business income is separate from the presumptive profession's
          # deemed income; replacing it would silently drop the entered amount.
          input[:business_income] + deemed
        end

        def old_deductions
          eighty_c = [ input[:deductions][:section_80c], config.deduction_limit(:section_80c_total) ].min
          nps = [ input[:deductions][:section_nps], config.deduction_limit(:section_80ccd_1b) ].min
          # 80D has separate self/family and parents buckets with their own
          # age-based caps (see the tax-rules doc), so one combined amount
          # would silently drop the parents' premiums past the self cap.
          self_health = [
            input[:deductions][:section_80d],
            config.deduction_limit(:section_80d, senior? ? :self_senior : :self_below_60)
          ].min
          parents_health = [
            input[:deductions][:section_80d_parents],
            config.deduction_limit(:section_80d, input[:parents_senior] ? :parents_senior : :parents_below_60)
          ].min
          health = self_health + parents_health
          home = [ input[:deductions][:home_loan_interest], config.deduction_limit(:section_24b_self_occupied) ].min
          savings_interest = [ input[:deductions][:section_80tta], senior? ? config.deduction_limit(:section_80ttb) : config.deduction_limit(:section_80tta) ].min
          other = input[:deductions][:other]
          basic_da = input[:basic_salary] + input[:dearness_allowance]
          employer_nps = [ input[:deductions][:employer_nps], basic_da * 0.10.to_d ].min
          total = eighty_c + nps + health + home + savings_interest + other + employer_nps

          { detail: { section_80c: eighty_c, section_80d: self_health, section_80d_parents: parents_health, section_nps: nps, home_loan_interest: home, section_80tta: savings_interest, employer_nps: employer_nps, other: other }, total: total }
        end

        def new_deductions
          # Employer NPS is the one large deduction the new regime allows.
          employer_nps_cap = (input[:basic_salary] + input[:dearness_allowance]) * config.deduction_limit(:section_80ccd_2, :new_regime)
          employer_nps = [ input[:deductions][:employer_nps], employer_nps_cap ].min

          { detail: { employer_nps: employer_nps }, total: employer_nps }
        end

        def hra_result
          @hra_result ||= begin
            basic_da = input[:basic_salary] + input[:dearness_allowance]
            hra = input[:hra_received]
            rent = input[:rent_paid]
            percent = input[:metro] ? 50.to_d : 40.to_d

            if basic_da.zero? || hra.zero? || rent.zero?
              # Without the salary and rent inputs there is no statutory HRA
              # calculation to do. The tax profile can still carry the
              # exemption the household actually claimed; using it here stops
              # the estimate from reporting zero and understating the
              # old-regime benefit the profile card already shows.
              declared = input[:declared_hra_exemption]
              # The declared figure is what the household actually claimed, but
              # an exemption can never exceed the HRA it exempts or the rent it
              # covers, so cap it by whichever of those limbs were entered.
              declared = [ declared, hra ].min if hra.positive?
              declared = [ declared, rent ].min if rent.positive?

              if declared.positive?
                { exemption: declared, limiting_factor: :declared, basic_da: basic_da }
              else
                { exemption: 0.to_d, limiting_factor: nil, basic_da: basic_da }
              end
            else
              rent_limb = [ rent - (basic_da * 0.10.to_d), 0.to_d ].max
              salary_limb = basic_da * percent / 100
              exemption = [ hra, salary_limb, rent_limb ].min
              factor = if exemption == hra then :actual_hra
              elsif exemption == salary_limb then input[:metro] ? :metro_50 : :non_metro_40
              else :rent_minus_10_percent
              end

              { exemption: exemption, limiting_factor: factor, basic_da: basic_da, rent_limb: rent_limb, salary_limb: salary_limb }
            end
          end
        end

        def slab_tax(income, regime)
          breakdown = []
          lower = 0.to_d
          remaining = income
          tax = 0.to_d
          config.slabs(regime: regime, age_band: input[:age_band]).each do |slab|
            break if remaining <= 0

            upper = slab[:up_to]
            width = upper ? [ upper - lower, 0.to_d ].max : remaining
            amount = [ remaining, width ].min
            line_tax = amount * slab[:rate]
            tax += line_tax
            breakdown << {
              label: upper ? "#{lower.to_i} - #{upper.to_i}" : "Above #{lower.to_i}",
              rate: (slab[:rate] * 100),
              amount: amount,
              tax: line_tax.round(2)
            }
            remaining -= amount
            lower = upper if upper
          end
          { tax: tax.round(2), breakdown: breakdown }
        end

        # The rate on the last rupee of normal-rate income. Special-rate gains
        # have their own rates and are shown separately.
        def marginal_rate_for(income, regime)
          rate = 0.to_d
          config.slabs(regime: regime, age_band: input[:age_band]).each do |slab|
            rate = slab[:rate]
            break if slab[:up_to].nil? || income <= slab[:up_to]
          end
          (rate * 100).to_d
        end

        def rebate_for(regime, total_income, normal_tax)
          rule = config.rebate(regime)
          return 0.to_d unless input[:resident]
          return 0.to_d if total_income > rule[:income_ceiling]

          [ normal_tax, rule[:max] ].min
        end

        def marginal_relief(regime, total_income, slab_tax, special_tax, rebate)
          rule = config.rebate(regime)
          return 0.to_d unless input[:resident]
          return 0.to_d unless rule[:marginal_relief]
          return 0.to_d if total_income <= rule[:income_ceiling]

          excess = total_income - rule[:income_ceiling]
          normal_after = [ slab_tax - rebate, 0.to_d ].max
          total_before = normal_after + special_tax
          [ total_before - excess, 0.to_d ].max
        end

        def surcharge_for(regime, total_income, tax_after_rebate, normal_tax, stcg_tax:, ltcg_tax:)
          rate = config.surcharge_bands(regime).select { |band| total_income > band[:over] }.map { |band| band[:rate] }.max || 0.to_d
          return 0.to_d if rate.zero?

          # The 15% surcharge cap applies to both 111A STCG and 112A LTCG;
          # normal income keeps the full surcharge rate.
          special_rate = [ rate, config.special_surcharge_cap ].min
          surcharge = (normal_tax * rate) + (stcg_tax * special_rate) + (ltcg_tax * special_rate)
          return surcharge.round(2) if total_income <= 50_00_000.to_d

          threshold = config.surcharge_bands(regime).select { |band| total_income > band[:over] }.map { |band| band[:over] }.max
          tax_at_threshold = estimate_tax_before_cess_at(threshold, regime)
          ceiling = tax_at_threshold + (total_income - threshold)
          [ surcharge, [ ceiling - tax_after_rebate, 0.to_d ].max ].min.round(2)
        end

        # Tax before cess at a threshold, used only for surcharge marginal relief.
        def estimate_tax_before_cess_at(threshold, regime)
          std = config.standard_deduction(regime)
          hra = regime == :old ? hra_result[:exemption] : 0.to_d
          salary = [ input[:gross_salary] - std - hra, 0 ].max
          deductions = regime == :old ? old_deductions[:total] : new_deductions[:total]
          actual_normal = [ salary + business_income + input[:other_income] - deductions, 0 ].max
          stcg = input[:stcg_equity]
          ltcg = input[:ltcg_equity]
          ltcg_taxable = [ ltcg - config.capital_gains(:listed_equity)["exemption"].to_d, 0 ].max
          special_income = stcg + ltcg
          special_tax = (stcg * config.capital_gains(:listed_equity)["stcg"].to_d) +
                        (ltcg_taxable * config.capital_gains(:listed_equity)["ltcg"].to_d)
          normal = [ actual_normal, [ threshold - special_income, 0 ].max ].min
          slab = slab_tax(normal, regime)[:tax]
          rebate = rebate_for(regime, threshold, slab)
          [ [ slab - rebate, 0 ].max + special_tax, 0 ].max
        end

        def break_even(new_result, old_result)
          if old_result[:total_tax] <= new_result[:total_tax]
            return { required_total_deductions: 0.to_d, gap: 0.to_d, old_regime_wins_by: (new_result[:total_tax] - old_result[:total_tax]).abs }
          end

          current_total = old_result[:total_deductions] + old_result[:hra_exemption]
          low = 0.to_d
          high = 20_00_000.to_d
          25.times do
            mid = (low + high) / 2
            if old_tax_with_extra(mid) <= new_result[:total_tax]
              high = mid
            else
              low = mid
            end
          end
          { required_total_deductions: (current_total + high).ceil(-3), gap: high.ceil(-3), old_regime_wins_by: 0.to_d }
        end

        def old_tax_with_extra(extra)
          original = input[:deductions][:other]
          @input = input.merge(deductions: input[:deductions].merge(other: original + extra))
          estimate(:old)[:total_tax]
        ensure
          @input = input.merge(deductions: input[:deductions].merge(other: original))
        end

        def warnings(new_result, old_result)
          list = []
          list << "old_cliff" if input[:resident] && old_result[:total_income] > 5_00_000.to_d && old_result[:total_income] < 6_00_000.to_d
          list << "new_marginal" if input[:resident] && new_result[:total_income] > 12_00_000.to_d && new_result[:total_income] < 13_00_000.to_d
          list << "hra_needs_basic" if input[:hra_received].positive? && input[:basic_salary].zero? && hra_result[:limiting_factor] != :declared
          list << "only_listed_equity" if input[:stcg_equity].positive? || input[:ltcg_equity].positive?
          list << "presumptive_cap" if input[:professional_receipts] > 75_00_000.to_d
          list
        end

        def round_to_ten(value)
          (value / 10).round * 10
        end

        def senior?
          input[:age_band].to_sym == :age_60_79 || input[:age_band].to_sym == :age_80_plus
        end

        def dec(value)
          number = BigDecimal(value.to_s.presence || "0")
          number.negative? ? 0.to_d : number
        rescue ArgumentError
          0.to_d
        end

        def normalize_age_band(value)
          band = value.to_s.to_sym
          %i[below_60 age_60_79 age_80_plus].include?(band) ? band : :below_60
        end

        def truthy?(value)
          [ true, "1", "true", "on", "yes" ].include?(value)
        end
    end
  end
end
