# frozen_string_literal: true

# One person's income-tax estimate for one year. It reads the same TaxProfile
# the planning page edits, so declared deductions are not entered twice, and
# shows the new and old regimes side by side rather than picking one silently.
class TaxCalculatorController < ApplicationController
  before_action :require_preview_features!

  def show
    prepare
  end

  def update
    prepare_profile
    if @profile.update(profile_params)
      redirect_to tax_calculator_path, notice: t("tax_calculator.saved"), status: :see_other
    else
      prepare
      render :show, status: :unprocessable_entity
    end
  end

  def prefill_from_transactions
    prepare_profile
    apply_profile_defaults
    matches = FinancialPlanning::Tax::TransactionPrefill.new(
      family: Current.family, user: Current.user, financial_year: @profile.financial_year
    ).scan

    if matches.empty?
      return redirect_to tax_calculator_path, alert: t("tax_calculator.prefill.none"), status: :see_other
    end

    matches.each do |field, match|
      setter = "#{field}="
      next unless @profile.respond_to?(setter)

      current = @profile.public_send(field).to_s.to_d
      @profile.public_send(setter, [ current, match.amount ].max)
    end
    @profile.update_calculator_inputs!(
      "transaction_prefill" => matches.transform_values { |match| { "amount" => match.amount.to_s("F"), "count" => match.count } }
    )
    @profile.save!

    redirect_to tax_calculator_path, notice: t("tax_calculator.prefill.applied", count: matches.size), status: :see_other
  end

  def toggle_checklist
    prepare_profile
    apply_profile_defaults
    key = params[:item].to_s

    unless TaxProfile::CHECKLIST_KEYS.include?(key)
      return redirect_to tax_calculator_path, alert: t("tax_calculator.checklist.invalid"), status: :see_other
    end

    @profile.toggle_tax_checklist!(
      key,
      done: ActiveModel::Type::Boolean.new.cast(params[:done]),
      financial_year: @profile.financial_year
    )
    redirect_to tax_calculator_path, notice: t("tax_calculator.checklist.saved"), status: :see_other
  end

  def prefill_capital_gains
    prepare_profile
    apply_profile_defaults
    estimate = FinancialPlanning::CapitalGainsEstimate.new(
      Current.family,
      user: Current.user,
      tax_readiness: FinancialPlanning::TaxReadiness.new(
        Current.family, user: Current.user, financial_year: @profile.financial_year
      )
    )
    person = estimate.estimates.find { |entry| entry.owner == Current.user }
    total_taxable_gain = person ? person.short_term_taxable + person.long_term_taxable : 0.to_d

    if person.nil? || total_taxable_gain.zero?
      # Slab-taxed gains exist but the calculator has no STCG/LTCG field for
      # them; say so rather than reporting a successful empty prefill.
      return redirect_to tax_calculator_path, alert: t("tax_calculator.capital_gains_prefill.none"), status: :see_other
    end

    gains = person.realised_gains
    # The calculator's fields are section 111A/112A listed-equity amounts. Gold,
    # property, foreign/unlisted shares and debt funds have different rates, so
    # only listed-equity gains may be prefilled here.
    listed_short_term = [ gains.listed_equity_short_term_gain, 0 ].max
    listed_long_term = [ gains.listed_equity_long_term_gain, 0 ].max

    if listed_short_term.zero? && listed_long_term.zero?
      return redirect_to tax_calculator_path,
                         alert: t("tax_calculator.capital_gains_prefill.no_equity_gains"),
                         status: :see_other
    end

    @profile.stcg_equity = listed_short_term.to_s("F")
    @profile.ltcg_equity = listed_long_term.to_s("F")
    @profile.save!

    other_gains = total_taxable_gain + person.exemption_used - listed_short_term - listed_long_term
    notice_key = other_gains.positive? ? "applied_with_other_gains" : "applied"

    redirect_to tax_calculator_path,
                notice: t("tax_calculator.capital_gains_prefill.#{notice_key}"),
                status: :see_other
  end

  def upload_salary_slip
    prepare_profile
    apply_profile_defaults
    file = params.dig(:tax_profile, :salary_slip)

    unless file.respond_to?(:content_type) && file.content_type == "application/pdf" && file.size.to_i <= 10.megabytes
      return redirect_to tax_calculator_path, alert: t("tax_calculator.salary_slip.invalid_file"), status: :see_other
    end

    @profile.save! unless @profile.persisted?
    @profile.salary_slip.attach(file)
    @profile.update_calculator_inputs!("salary_slip_status" => "processing", "salary_slip_error" => nil)
    TaxSalarySlipExtractionJob.perform_later(@profile.id)

    redirect_to tax_calculator_path, notice: t("tax_calculator.salary_slip.uploaded"), status: :see_other
  end

  private
    def prepare_profile
      @profile ||= Current.family.tax_profiles.find_or_initialize_by(user: Current.user)
    end

    def prepare
      prepare_profile
      apply_profile_defaults
      @breadcrumbs = [
        [ t("breadcrumbs.home"), root_path ],
        [ t("breadcrumbs.financial_planning"), financial_planning_path ],
        [ t("breadcrumbs.tax_calculator"), nil ]
      ]
      @years = FinancialPlanning::Tax::YearConfig.available_years
      @result = calculate_result
      @suggestions = @result ? FinancialPlanning::Tax::Optimiser.new(profile: @profile, result: @result).suggestions : []
    end

    def apply_profile_defaults
      @profile.financial_year = FinancialPlanning::Tax::YearConfig.current_financial_year if @profile.financial_year.blank?
      @profile.age_band = "below_60" if @profile.age_band.blank?
      @profile.resident = true if @profile.resident.nil?
    end

    def calculate_result
      return nil unless input_present?

      FinancialPlanning::Tax::Calculator.new(
        financial_year: @profile.financial_year,
        input: calculator_input
      ).compare
    rescue FinancialPlanning::Tax::YearConfig::UnknownFinancialYear
      nil
    end

    def input_present?
      %i[gross_salary other_income business_income professional_receipts stcg_equity ltcg_equity].any? do |field|
        @profile.public_send(field).to_s.to_d.positive?
      end
    end

    def calculator_input
      {
        gross_salary: @profile.gross_salary,
        basic_salary: @profile.basic_salary,
        dearness_allowance: @profile.dearness_allowance,
        hra_received: @profile.hra_received,
        rent_paid: @profile.rent_paid,
        declared_hra_exemption: @profile.hra_exemption,
        metro: @profile.metro,
        age_band: @profile.age_band,
        resident: @profile.resident,
        other_income: @profile.other_income,
        business_income: @profile.business_income,
        professional_receipts: @profile.professional_receipts,
        stcg_equity: @profile.stcg_equity,
        ltcg_equity: @profile.ltcg_equity,
        tds_paid: @profile.tds_paid,
        advance_tax_paid: @profile.advance_tax_paid,
        section_80c: @profile.deductions_80c,
        section_80d: @profile.deductions_80d,
        section_80d_parents: @profile.deductions_80d_parents,
        parents_senior: @profile.parents_senior,
        section_nps: @profile.deductions_nps,
        home_loan_interest: @profile.home_loan_interest,
        section_80tta: @profile.section_80tta,
        employer_nps: @profile.employer_nps,
        other_deductions: @profile.other_deductions
      }
    end

    def profile_params
      params.require(:tax_profile).permit(
        :regime, *TaxProfile::CALCULATOR_FIELDS, *TaxProfile::DEDUCTION_ATTRIBUTES
      )
    end
end
