# frozen_string_literal: true

# Reads an uploaded salary slip in the background and writes the amounts back to
# the TaxProfile. The page shows "processing" until this finishes and reports a
# readable error when it cannot find salary fields.
class TaxSalarySlipExtractionJob < ApplicationJob
  queue_as :default

  def perform(profile_id)
    profile = TaxProfile.find_by(id: profile_id)
    return unless profile&.salary_slip&.attached?

    profile.update_calculator_inputs!("salary_slip_status" => "processing", "salary_slip_error" => nil)
    fields = FinancialPlanning::Tax::SalarySlipExtractor.new(profile).call
    profile.update_calculator_inputs!(
      fields.stringify_keys.merge("salary_slip_status" => "parsed", "salary_slip_error" => nil)
    )
  rescue => error
    profile&.update_calculator_inputs!(
      "salary_slip_status" => "failed",
      "salary_slip_error" => error.message.to_s.first(300)
    )
  end
end
