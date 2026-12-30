# frozen_string_literal: true

module PagesHelper
  # Cards heavy enough to defer behind a lazy Turbo frame. The frame asks
  # PagesController#section for the card's HTML when it enters the viewport.
  def lazy_dashboard_section?(key)
    PagesController::LAZY_DASHBOARD_SECTIONS.include?(key)
  end
end
