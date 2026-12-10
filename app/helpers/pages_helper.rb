# frozen_string_literal: true

module PagesHelper
  # Cards heavy enough to defer on a phone. Desktop keeps the eager render.
  LAZY_MOBILE_DASHBOARD_SECTIONS = %w[
    investment_summary
    net_worth_chart
    balance_sheet
    money_flow
    spending_trend
    outflows_donut
  ].freeze

  def lazy_mobile_dashboard_section?(key)
    mobile_browser? && LAZY_MOBILE_DASHBOARD_SECTIONS.include?(key)
  end
end
