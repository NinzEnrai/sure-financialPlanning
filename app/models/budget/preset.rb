# frozen_string_literal: true

# A named starting point for a monthly budget. It changes only the household's
# Needs/Wants/Savings targets and fills categories that still have a zero limit;
# it never overwrites an amount the owner already set.
class Budget::Preset
  InvalidPreset = Class.new(StandardError)

  PRESETS = {
    "balanced" => {
      needs: 50, wants: 30, savings: 20,
      title: "Balanced"
    },
    "wealth_builder" => {
      needs: 40, wants: 20, savings: 40,
      title: "Wealth Builder"
    },
    "home_and_life" => {
      needs: 60, wants: 25, savings: 15,
      title: "Home & Life"
    },
    "live_a_little" => {
      needs: 45, wants: 35, savings: 20,
      title: "Live a Little"
    }
  }.freeze

  Result = Data.define(:key, :filled_count, :targets)

  attr_reader :budget, :key

  def initialize(budget, key:)
    @budget = budget
    @key = key.to_s
  end

  def apply!
    config = PRESETS[key]
    raise InvalidPreset, key unless config

    filled_count = 0
    Budget.transaction do
      update_targets!(config)
      filled_count = fill_empty_categories!
    end

    Result.new(
      key: key,
      filled_count: filled_count,
      targets: config.slice(:needs, :wants, :savings)
    )
  end

  private
    def family
      budget.family
    end

    def update_targets!(config)
      setting = family.planning_setting || family.build_planning_setting
      setting.update!(
        needs_target_pct: config[:needs],
        wants_target_pct: config[:wants],
        savings_target_pct: config[:savings]
      )
    end

    # Parent envelopes already contain their subcategories' limits, so only
    # zero-limit leaves are candidates; updating a child syncs its parent.
    def fill_empty_categories!
      categories = budget.budget_categories.includes(:category).to_a
      child_parent_ids = categories.filter_map { |budget_category| budget_category.category&.parent_id }.to_set
      candidates = categories.select do |budget_category|
        category = budget_category.category
        next false if category.nil?
        next false unless budget_category.budgeted_spending.to_d.zero?
        next false unless budget_category.subcategory? || !child_parent_ids.include?(category.id)

        budget_category.avg_monthly_expense.to_d.positive?
      end

      total = candidates.sum { |budget_category| budget_category.avg_monthly_expense.to_d }
      capacity = budget.available_to_allocate.to_d
      return 0 if total.zero? || capacity <= 0

      scale = [ capacity / total, 1.to_d ].min
      candidates.each do |budget_category|
        amount = (budget_category.avg_monthly_expense.to_d * scale).round(2)
        next unless amount.positive?

        budget_category.update_budgeted_spending!(amount)
      end
      candidates.size
    end
end
