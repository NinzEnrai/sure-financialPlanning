require "application_system_test_case"

class MobileCorePagesTest < ApplicationSystemTestCase
  PHONE = [ 390, 844 ].freeze

  setup do
    user = users(:family_admin)
    user.update!(preferences: (user.preferences || {}).merge("preview_features_enabled" => true))
    sign_in user
    page.current_window.resize_to(*PHONE)
  end

  test "core pages fit a phone viewport and expose the bottom navigation" do
    pages = {
      dashboard: root_path,
      transactions: transactions_path,
      budgets: budgets_path,
      plan: plan_path,
      reports: reports_path,
      bank_alerts: settings_bank_alerts_path
    }

    pages.each do |name, path|
      visit path
      if name == :bank_alerts
        assert_selector "#settings-nav-container", visible: true
      else
        assert_selector "nav.fixed.bottom-0", visible: true, text: I18n.t("layouts.application.nav.home")
      end
      assert_no_horizontal_overflow(name)
    end
  end

  private
    def assert_no_horizontal_overflow(page_name)
      result = page.evaluate_script(<<~JS)
        (() => {
          const viewportWidth = document.documentElement.clientWidth;
          const offenders = [...document.querySelectorAll("body *")].filter((element) => {
            const rect = element.getBoundingClientRect();
            return rect.width > 0 && (rect.right > viewportWidth + 1 || rect.left < -1);
          }).slice(0, 5).map((element) => element.tagName + "." + String(element.className).slice(0, 60));

          return { viewportWidth, scrollWidth: document.documentElement.scrollWidth, offenders };
        })()
      JS

      assert_operator result["scrollWidth"], :<=, result["viewportWidth"] + 1,
        "#{page_name} overflows horizontally: #{result["offenders"].inspect}"
    end
end
