# frozen_string_literal: true

module TaxCalculatorHelper
  # Money in the family's currency. The calculator works in plain BigDecimals;
  # only the view turns them into Money.
  def tax_money(amount)
    format_money(Money.new(amount.to_d, Current.family.currency))
  end

  def tax_percent(value)
    number_to_percentage(value.to_d, precision: value.to_d == value.to_d.round ? 0 : 1)
  end

  def tax_regime_label(regime)
    t("tax_calculator.regimes.#{regime}")
  end

  def tax_balance_text(result)
    balance = result[:total_tax] - result[:taxes_paid]
    if balance.negative?
      t("tax_calculator.result.refund", amount: tax_money(balance.abs))
    else
      t("tax_calculator.result.payable", amount: tax_money(balance))
    end
  end

  def tax_slab_width(line, result)
    total = result[:total_income].to_d
    return 0 if total.zero?

    ((line[:amount].to_d / total) * 100).round(1)
  end

  def tax_current_deductions(result)
    result[:total_deductions].to_d + result[:hra_exemption].to_d
  end

  # Quarterly dates are cumulative percentages of the year's liability. The
  # schedule only applies when the net liability after TDS is above ₹10,000.
  def tax_advance_schedule(result, financial_year:)
    liability = result[:total_tax].to_d - result[:taxes_paid].to_d
    return [] unless liability > 10_000.to_d
    # Resident seniors without business/professional income are exempt from
    # advance tax under section 207(2).
    senior = %i[age_60_79 age_80_plus].include?(result[:age_band].to_s.to_sym)
    if senior && result[:resident] && result[:business_income].to_d.zero?
      return []
    end

    start_year = financial_year.split("-").first.to_i
    [
      [ Date.new(start_year, 6, 15), 15 ],
      [ Date.new(start_year, 9, 15), 45 ],
      [ Date.new(start_year, 12, 15), 75 ],
      [ Date.new(start_year + 1, 3, 15), 100 ]
    ].map do |date, percentage|
      { date: date, label: I18n.l(date, format: :short), amount: (liability * percentage / 100).round(2) }
    end
  end

  def tax_hra_limiting_factor(factor)
    return nil if factor.nil?

    t("tax_calculator.hra.factors.#{factor}")
  end
end
