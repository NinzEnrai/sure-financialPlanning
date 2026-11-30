# Declared per-person tax inputs: regime and the deductions a household has
# already made. This is a record for the household and its chartered
# accountant, not a tax engine: no rate, slab or liability is computed here
# while current-year rules are unverified.
#
# One profile per person per family. The tax unit is a person (PAN), not the
# household, so nothing here sums across people into a single liability.
class TaxProfile < ApplicationRecord
  REGIMES = %w[old new].freeze

  DEDUCTION_ATTRIBUTES = %i[
    deductions_80c deductions_80d deductions_nps hra_exemption home_loan_interest
  ].freeze

  # Calculator-only inputs, stored as one JSON document so adding a tax-year
  # field does not need a migration. Declared deductions stay in their decimal
  # columns above and are the single source for both the profile card and the
  # calculator.
  CALCULATOR_FIELDS = %i[
    financial_year gross_salary basic_salary dearness_allowance hra_received
    rent_paid metro age_band resident other_income business_income
    professional_receipts stcg_equity ltcg_equity tds_paid advance_tax_paid
    employer_nps other_deductions section_80tta deductions_80d_parents parents_senior
  ].freeze

  NUMERIC_CALCULATOR_FIELDS = CALCULATOR_FIELDS - %i[financial_year age_band resident metro parents_senior]

  has_one_attached :salary_slip, dependent: :purge_later

  belongs_to :family
  belongs_to :user

  validates :regime, inclusion: { in: REGIMES }, allow_nil: true
  validates :financial_year, inclusion: { in: FinancialPlanning::Tax::YearConfig.available_years }, allow_blank: true
  validates :age_band, inclusion: { in: %w[below_60 age_60_79 age_80_plus] }, allow_blank: true
  validates(*DEDUCTION_ATTRIBUTES, numericality: { greater_than_or_equal_to: 0 })
  validate :user_belongs_to_family
  validate :calculator_numbers_are_non_negative

  # The form submits empty select/input values as "", and a decimal column casts
  # that to nil. Without normalising, clearing the regime would fail the
  # inclusion check and clearing a deduction would fail numericality.
  before_validation :normalize_optional_fields

  # Small, persistent actions the owner can tick off during the year. They are
  # stored inside calculator_inputs, keyed by financial year, so changing year
  # keeps the old year's checklist intact.
  CHECKLIST_KEYS = %w[collect_80c health_80d nps hra advance_tax proofs].freeze

  CALCULATOR_FIELDS.each do |field|
    define_method(field) { calculator_inputs.to_h[field.to_s] }
    define_method("#{field}=") { |value| self.calculator_inputs = calculator_inputs.to_h.merge(field.to_s => value) }
  end

  def calculator_input(key)
    calculator_inputs.to_h[key.to_s]
  end

  def update_calculator_inputs!(values)
    if persisted?
      with_lock { update!(calculator_inputs: calculator_inputs.to_h.merge(values.stringify_keys)) }
    else
      update!(calculator_inputs: calculator_inputs.to_h.merge(values.stringify_keys))
    end
  end

  def tax_checklist_for(financial_year = nil)
    year = (financial_year.presence || self.financial_year.presence || FinancialPlanning::Tax::YearConfig.current_financial_year).to_s
    calculator_inputs.to_h.dig("tax_checklist", year) || {}
  end

  def tax_checklist_done?(key, financial_year = nil)
    tax_checklist_for(financial_year)[key.to_s].to_s == "true"
  end

  def toggle_tax_checklist!(key, done:, financial_year: nil)
    return false unless CHECKLIST_KEYS.include?(key.to_s)

    year = (financial_year.presence || self.financial_year.presence || FinancialPlanning::Tax::YearConfig.current_financial_year).to_s
    inputs = calculator_inputs.to_h.deep_dup
    inputs["tax_checklist"] ||= {}
    inputs["tax_checklist"][year] ||= {}
    inputs["tax_checklist"][year][key.to_s] = ActiveModel::Type::Boolean.new.cast(done) ? true : false
    update!(calculator_inputs: inputs)
  end

  def total_declared_deductions
    # Parent/80D-premium bucket lives in calculator_inputs (no column), so it
    # has to be added explicitly or this card disagrees with the calculator,
    # which does deduct it.
    declared = DEDUCTION_ATTRIBUTES.sum { |attribute| public_send(attribute).to_d }
    (declared + deductions_80d_parents.to_d).round(2)
  end

  def total_declared_deductions_money
    Money.new(total_declared_deductions, family.currency)
  end

  private
    def calculator_numbers_are_non_negative
      NUMERIC_CALCULATOR_FIELDS.each do |field|
        raw = public_send(field)
        next if raw.blank?

        number = BigDecimal(raw.to_s.delete(","))
        errors.add(field, "must be a non-negative number") unless number.finite? && !number.negative?
      rescue ArgumentError
        errors.add(field, "must be a non-negative number")
      end
    end

    def normalize_optional_fields
      self.regime = regime.presence
      self.calculator_inputs = {} if calculator_inputs.blank?
      DEDUCTION_ATTRIBUTES.each { |attribute| self[attribute] = 0 if self[attribute].nil? }
    end

    def user_belongs_to_family
      return if user.nil? || family.nil? || user.family_id == family_id

      errors.add(:user, "must belong to this family")
    end
end
