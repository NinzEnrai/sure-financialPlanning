require "test_helper"

class TaxCalculatorControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    sign_in @user
    ensure_tailwind_build
  end

  test "shows the empty calculator before any income is entered" do
    get tax_calculator_url

    assert_response :success
    assert_includes response.body, "Tax calculator"
  end

  test "saves the profile and renders both regimes" do
    patch tax_calculator_url, params: {
      tax_profile: {
        financial_year: "2026-27",
        age_band: "below_60",
        resident: "1",
        gross_salary: "1800000",
        basic_salary: "900000",
        hra_received: "360000",
        rent_paid: "420000",
        metro: "1",
        deductions_80c: "150000"
      }
    }

    assert_redirected_to tax_calculator_url
    profile = TaxProfile.find_by!(user: @user)
    assert_equal "1800000", profile.gross_salary
    assert_equal 150_000, profile.deductions_80c.to_i

    follow_redirect!
    assert_response :success
    assert_includes response.body, "Old-regime break-even"
    assert_includes response.body, "New regime"
    assert_includes response.body, "Old regime"
  end

  test "saves the 80D parents inputs and shows them on the calculator" do
    patch tax_calculator_url, params: {
      tax_profile: {
        financial_year: "2026-27",
        age_band: "below_60",
        resident: "1",
        gross_salary: "1200000",
        deductions_80d: "25000",
        deductions_80d_parents: "25000",
        parents_senior: "0"
      }
    }

    assert_redirected_to tax_calculator_url
    follow_redirect!

    assert_response :success
    profile = TaxProfile.find_by!(user: @user)
    assert_equal "25000", profile.deductions_80d_parents
    assert_equal "0", profile.parents_senior
    assert_includes response.body, I18n.t("tax_calculator.form.deductions_80d_parents")
  end

  test "uses the HRA exemption declared on the profile when rent inputs are empty" do
    patch tax_calculator_url, params: {
      tax_profile: {
        financial_year: "2026-27",
        age_band: "below_60",
        resident: "1",
        gross_salary: "1800000",
        hra_exemption: "200000"
      }
    }

    assert_redirected_to tax_calculator_url
    follow_redirect!

    assert_response :success
    assert_includes response.body, I18n.t("tax_calculator.hra.declared_note")
  end

  test "capital gains prefill uses the selected financial year" do
    patch tax_calculator_url, params: { tax_profile: { financial_year: "2025-26" } }
    assert_redirected_to tax_calculator_url

    estimate = mock("capital gains estimate")
    estimate.stubs(:estimates).returns([])
    readiness = stub("readiness")

    # Without the year, the estimate silently uses the current FY and writes
    # this year's gains into the selected year's fields.
    FinancialPlanning::TaxReadiness.expects(:new)
      .with(@user.family, user: @user, financial_year: "2025-26")
      .returns(readiness)
    FinancialPlanning::CapitalGainsEstimate.expects(:new)
      .with(@user.family, user: @user, tax_readiness: readiness)
      .returns(estimate)

    post capital_gains_tax_calculator_url

    assert_redirected_to tax_calculator_url
  end

  test "rejects a negative calculator amount" do
    patch tax_calculator_url, params: {
      tax_profile: { financial_year: "2026-27", gross_salary: "-100000" }
    }

    assert_response :unprocessable_entity
    assert_match(/non-negative/, response.body)
  end

  test "accepts a salary-slip PDF and enqueues extraction" do
    assert_enqueued_with(job: TaxSalarySlipExtractionJob) do
      post salary_slip_tax_calculator_url, params: {
        tax_profile: {
          salary_slip: Rack::Test::UploadedFile.new(
            Rails.root.join("test/fixtures/files/imports/sample_bank_statement.pdf"),
            "application/pdf"
          )
        }
      }
    end

    assert_redirected_to tax_calculator_url
    profile = TaxProfile.find_by!(user: @user)
    assert profile.salary_slip.attached?
  end

  test "prefills deductions from matching transaction categories" do
    category = Category.create!(name: "80C ELSS", family: @user.family, color: "#123456")
    Entry.create!(
      account: accounts(:depository),
      entryable: Transaction.create!(category: category),
      date: Date.new(2026, 5, 1),
      name: "ELSS purchase",
      amount: 12_000,
      currency: "USD"
    )

    post prefill_tax_calculator_url

    assert_redirected_to tax_calculator_url
    profile = TaxProfile.find_by!(user: @user)
    assert_equal 12_000, profile.deductions_80c.to_i
    assert profile.calculator_input("transaction_prefill").present?
  end

  test "prefills listed-equity gains from recorded trades" do
    person = Struct.new(:owner, :short_term_taxable, :long_term_taxable, :slab_taxable, :exemption_used, :realised_gains).new(
      @user, 10_000.to_d, 50_000.to_d, 0.to_d, 125_000.to_d,
      stub(listed_equity_short_term_gain: 10_000.to_d, listed_equity_long_term_gain: 175_000.to_d)
    )
    estimate = stub(estimates: [ person ])
    FinancialPlanning::CapitalGainsEstimate.stubs(:new).returns(estimate)

    post capital_gains_tax_calculator_url

    assert_redirected_to tax_calculator_url
    profile = TaxProfile.find_by!(user: @user)
    assert_equal 10_000, profile.stcg_equity.to_i
    # Gross listed-equity gain: the calculator applies the 1.25 lakh exemption.
    assert_equal 175_000, profile.ltcg_equity.to_i
  end

  test "does not prefill non-listed-equity gains into the equity fields" do
    patch tax_calculator_url, params: { tax_profile: { financial_year: "2026-27" } }

    person = Struct.new(:owner, :short_term_taxable, :long_term_taxable, :slab_taxable, :exemption_used, :realised_gains).new(
      @user, 10_000.to_d, 0.to_d, 0.to_d, 0.to_d,
      stub(listed_equity_short_term_gain: 0.to_d, listed_equity_long_term_gain: 0.to_d)
    )
    estimate = stub(estimates: [ person ])
    FinancialPlanning::CapitalGainsEstimate.stubs(:new).returns(estimate)

    post capital_gains_tax_calculator_url

    assert_redirected_to tax_calculator_url
    profile = TaxProfile.find_by!(user: @user)
    assert_nil profile.stcg_equity
    assert_nil profile.ltcg_equity
  end

  test "marks and unmarks a checklist item" do
    post checklist_tax_calculator_url, params: { item: "collect_80c", done: "1" }

    assert_redirected_to tax_calculator_url
    profile = TaxProfile.find_by!(user: @user)
    assert profile.tax_checklist_done?("collect_80c")

    post checklist_tax_calculator_url, params: { item: "collect_80c", done: "0" }

    refute profile.reload.tax_checklist_done?("collect_80c")
  end

  test "rejects an unknown financial year with a visible error" do
    patch tax_calculator_url, params: { tax_profile: { financial_year: "2030-31" } }

    assert_response :unprocessable_entity
    assert_match(/Financial year/, response.body)
  end

  test "redirects users without preview access" do
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => false))

    get tax_calculator_url

    assert_redirected_to root_path
  end
end
