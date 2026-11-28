# frozen_string_literal: true

# Groups a month's budget categories into Monarch-style Flex buckets: Fixed,
# Flexible and Non-monthly. It is a read-only lens over the existing budget:
# no amount is recalculated and no rollover is applied.
#
# Money rules (verified against a real month):
# - Parent categories only. Their totals already include subcategory spending,
#   so counting both would double the plan and the spend.
# - Uncategorized spend is a spent-only row in Flexible; it is real money and
#   cannot be hidden just because it has no category.
# - "Left to spend" is budget.available_to_spend, the same figure the normal
#   budget page shows. Grouping must never invent a different total.
class Budget::FlexView
  BUCKET_KEYS = %w[fixed flexible non_monthly].freeze

  FIXED_PATTERNS = /rent|mortgage|emi|loan|insurance|utilit|electric|water|gas|internet|broadband|phone|subscription|school|tuition|childcare|maintenance|society|\btax\b|\bfee\b|maid|cook|salary/i
  NON_MONTHLY_PATTERNS = /annual|yearly|festival|gift|travel|holiday|vacation|repair|medical|doctor|dentist|hospital|education|course|car service|servicing/i

  Item = Data.define(:budget_category, :category, :bucket, :budgeted, :spent, :remaining)
  Group = Data.define(:key, :items, :budgeted, :spent, :remaining)

  def initialize(budget, user: nil)
    @budget = budget
    @user = user
  end

  def groups
    @groups ||= BUCKET_KEYS.map do |key|
      items = items_for(key)
      budgeted = items.sum(&:budgeted)
      spent = items.sum(&:spent)

      Group.new(key: key, items: items, budgeted: budgeted, spent: spent, remaining: budgeted - spent)
    end
  end

  def budgeted
    budget.budgeted_spending.to_d
  end

  def spent
    budget.actual_spending.to_d
  end

  # The figure the rest of the budget page uses; never recomputed from groups.
  def left_to_spend
    budget.available_to_spend.to_d
  end

  def unallocated
    budget.available_to_allocate.to_d
  end

  private
    attr_reader :budget, :user

    def items_for(key)
      items = parent_items.select { |item| item.bucket == key }
      items << uncategorized_item if key == "flexible" && uncategorized_item

      items.sort_by { |item| [ -item.spent, item.category&.name.to_s.downcase ] }
    end

    def parent_items
      @parent_items ||= budget.budget_categories.includes(:category).reject(&:subcategory?).filter_map do |budget_category|
        budgeted = budget_category.display_budgeted_spending.to_d
        spent = budget.budget_category_actual_spending(budget_category).to_d
        next if budgeted.zero? && spent.zero?

        build_item(budget_category, budgeted: budgeted, spent: spent)
      end
    end

    # Uncategorized is synthetic: it has spending but no plan. It always belongs
    # to Flexible so the money stays visible.
    def uncategorized_item
      return @uncategorized_item if defined?(@uncategorized_item)

      budget_category = budget.uncategorized_budget_category
      spent = budget.budget_category_actual_spending(budget_category).to_d

      @uncategorized_item =
        if spent.zero?
          nil
        else
          Item.new(
            budget_category: budget_category,
            category: nil,
            bucket: "flexible",
            budgeted: 0.to_d,
            spent: spent,
            remaining: -spent
          )
        end
    end

    def build_item(budget_category, budgeted:, spent:)
      Item.new(
        budget_category: budget_category,
        category: budget_category.category,
        bucket: bucket_for(budget_category.category),
        budgeted: budgeted,
        spent: spent,
        remaining: budgeted - spent
      )
    end

    def bucket_for(category)
      user&.budget_flex_bucket_for(category.id) || default_bucket(category)
    end

    def default_bucket(category)
      name = category.name.to_s
      return "fixed" if name.match?(FIXED_PATTERNS)
      return "non_monthly" if name.match?(NON_MONTHLY_PATTERNS)

      "flexible"
    end
end
