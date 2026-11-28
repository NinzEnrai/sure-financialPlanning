class AddTaxCalculatorInputsToTaxProfiles < ActiveRecord::Migration[8.1]
  # Calculator-specific inputs (salary, rent, capital gains, taxes paid) live
  # as one JSON document. The declared deduction columns stay the single source
  # for 80C/80D/NPS/HRA/home-loan interest, so the profile card and calculator
  # cannot disagree about those.
  def change
    add_column :tax_profiles, :calculator_inputs, :jsonb, null: false, default: {}
  end
end
