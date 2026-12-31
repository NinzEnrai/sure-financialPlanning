require "application_system_test_case"

class MobileCorePagesTest < ApplicationSystemTestCase
  PHONE = [ 390, 844 ].freeze

  setup do
    user = users(:family_admin)
    user.update!(preferences: (user.preferences || {}).merge("preview_features_enabled" => true))
    sign_in user
    page.current_window.resize_to(*PHONE)
  end

  test "core pages fit a 390px phone viewport and expose the bottom navigation" do
    assert_core_pages_fit(390)
  end

  test "core pages fit a 320px phone viewport" do
    assert_core_pages_fit(320)
  end

  test "dashboard exposes a thumb-reach transaction action" do
    visit root_path

    assert_selector "a[href='#{new_transaction_path}'][aria-label='#{I18n.t("transactions.index.new_transaction")}']", visible: true
  end

  test "mobile account sidebar loads on demand" do
    account = accounts(:depository)
    visit account_path(account)

    find("[data-action='app-layout#openMobileSidebar']").click
    assert_selector "#account-sidebar-tabs", visible: true
    assert_selector "a[href='#{account_path(account)}'][data-active-account]", visible: true
  end

  test "transaction filters fit a 320px viewport" do
    page.current_window.resize_to(320, 800)
    visit transactions_path
    find("button", text: I18n.t("transactions.searches.form.filter")).click

    panel = page.evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector('[data-DS--popover-target="content"]:not(.hidden)');
        if (!element) return null;
        const rect = element.getBoundingClientRect();
        return { left: Math.round(rect.left), right: Math.round(rect.right), viewport: document.documentElement.clientWidth };
      })()
    JS

    assert panel, "the filter panel did not open"
    assert_operator panel["left"], :>=, 0
    assert_operator panel["right"], :<=, panel["viewport"]
  end

  test "more menu closes with Escape" do
    visit root_path

    find("button[aria-label='#{I18n.t("layouts.application.nav.more")}']").click
    assert_link I18n.t("layouts.application.nav.plan")

    find("body").send_keys(:escape)
    assert_no_selector "a[href='#{plan_path}']", visible: true
  end

  test "dashboard and transactions fit a landscape phone" do
    page.current_window.resize_to(844, 390)

    [ root_path, transactions_path ].each do |path|
      visit path
      assert_selector "nav.fixed.bottom-0", visible: true
      assert_no_horizontal_overflow(path)
    end
  end

  test "bottom navigation targets stay tappable at 320px" do
    page.current_window.resize_to(320, 800)
    visit root_path

    targets = page.evaluate_script(<<~JS)
      [...document.querySelectorAll("nav.fixed.bottom-0 a, nav.fixed.bottom-0 button")].map((element) => {
        const rect = element.getBoundingClientRect();
        return { label: element.getAttribute("aria-label") || element.textContent.trim(), width: Math.round(rect.width), height: Math.round(rect.height) };
      })
    JS

    targets.each do |target|
      assert_operator target["width"], :>=, 44, "#{target["label"]} is too narrow"
      assert_operator target["height"], :>=, 44, "#{target["label"]} is too short"
    end
  end

  test "more menu exposes the secondary destinations" do
    visit root_path

    within "nav.fixed.bottom-0" do
      assert_selector "a", count: 4
      find("button[aria-label='#{I18n.t("layouts.application.nav.more")}']").click
    end

    assert_link I18n.t("layouts.application.nav.plan")
    click_link I18n.t("layouts.application.nav.plan")

    assert_current_path plan_path
  end

  private
    def assert_core_pages_fit(width)
      page.current_window.resize_to(width, 800)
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
