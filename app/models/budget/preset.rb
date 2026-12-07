# frozen_string_literal: true

# A named starting point for a monthly budget. It changes only the household's
# Needs/Wants/Savings targets and fills categories that still have a zero limit;
# it never overwrites an amount the owner already set.
class Budget::Preset
  InvalidPreset = Class.new(StandardError)

  PRESETS = {
    "balanced" => { needs: 50, wants: 30, savings: 20 },
    "wealth_builder" => { needs: 40, wants: 20, savings: 40 },
    "home_and_life" => { needs: 60, wants: 25, savings: 15 },
    "live_a_little" => { needs: 45, wants: 35, savings: 20 }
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
      candidates = categories.filter_map do |budget_category|
        next unless fillable?(budget_category, child_parent_ids)

        average = budget_category.avg_monthly_expense.to_d
        next unless average.positive?

        [ budget_category, average ]
      end

      total = candidates.sum { |_budget_category, average| average }
      capacity = budget.available_to_allocate.to_d
      return 0 if total.zero? || capacity <= 0

      scale = [ capacity / total, 1.to_d ].min
      filled_count = 0
      candidates.each do |budget_category, average|
        amount = (average * scale).round(2)
        next unless amount.positive?

        budget_category.update_budgeted_spending!(amount)
        filled_count += 1
      end
      filled_count
    end

    def fillable?(budget_category, child_parent_ids)
      category = budget_category.category
      return false if category.nil?
      return false unless budget_category.budgeted_spending.to_d.zero?

      budget_category.subcategory? || !child_parent_ids.include?(category.id)
    end
end
