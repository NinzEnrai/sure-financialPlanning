module BudgetsHelper
  # Forwards the current `owner` param (if any) so links generated while
  # viewing the household budget or a shared member's budget keep pointing
  # at that same budget instead of silently resetting to "mine". Defined
  # here (rather than only in BudgetOwnership) so it's available to any view
  # context, including isolated view tests that render budget partials
  # without a full BudgetsController/BudgetCategoriesController/
  # PlansController request cycle.
  def budget_owner_query
    params[:owner].present? ? { owner: params[:owner] } : {}
  end

  # A small emoji in front of each category in the Flex view. Monochrome Lucide
  # icons would need a different component; an emoji needs no asset and reads
  # immediately. The fallback is neutral rather than decorative.
  FLEX_CATEGORY_EMOJI = [
    [ /rent|mortgage|housing|home/, "🏠" ],
    [ /grocer|supermarket|provision/, "🛒" ],
    [ /food|dining|restaurant|cafe|coffee|swiggy|zomato/, "🍽️" ],
    [ /fuel|petrol|diesel|transport|uber|ola|metro|bus|train/, "🚗" ],
    [ /electric|water|gas|utility|utilities/, "💡" ],
    [ /internet|broadband|phone|mobile|recharge/, "📱" ],
    [ /insurance|lic|policy/, "🛡️" ],
    [ /health|medical|doctor|hospital|pharmacy|dental/, "🩺" ],
    [ /education|school|tuition|course|book/, "🎓" ],
    [ /gym|fitness|sport|health club/, "🏋️" ],
    [ /entertainment|movie|cinema|ott|netflix|spotify|game/, "🎬" ],
    [ /shopping|clothes|fashion|amazon|flipkart|myntra/, "🛍️" ],
    [ /travel|holiday|flight|hotel|vacation/, "✈️" ],
    [ /gift|festival|celebration|wedding/, "🎁" ],
    [ /loan|emi|credit card|debt/, "🏦" ],
    [ /invest|sip|mutual fund|stock|equity|nps|ppf/, "📈" ],
    [ /tax|fee|charge/, "🧾" ],
    [ /maid|cook|housekeep|repair|maintenance/, "🧹" ],
    [ /pet|vet/, "🐾" ],
    [ /subscription|membership/, "🔁" ]
  ].freeze

  def budget_flex_emoji(category)
    return "❓" if category.nil?

    name = category.name.to_s.downcase
    FLEX_CATEGORY_EMOJI.each { |pattern, emoji| return emoji if name.match?(pattern) }
    "🧾"
  end

  def budget_has_over_budget?(budget)
    return false unless budget.initialized?

    budget.budget_categories.any?(&:any_over_budget?) || budget.uncategorized_budget_category.any_over_budget?
  end

  def budget_categories_view_state(budget)
    @budget_categories_view_state ||= {}
    @budget_categories_view_state[budget.object_id] ||= build_budget_categories_view_state(budget)
  end

  private

    def build_budget_categories_view_state(budget)
      uncategorized_budget_category = budget.uncategorized_budget_category
      all_category_groups = BudgetCategory::Group.for(budget.budget_categories)

      over_budget_groups = if budget.initialized?
        filtered_groups_for(all_category_groups) { |budget_category| budget_category.any_over_budget? }
      else
        []
      end

      show_over_budget_uncategorized = budget.initialized? && uncategorized_budget_category.any_over_budget?
      over_budget_count = visible_count_for(over_budget_groups) { |budget_category| budget_category.any_over_budget? }
      over_budget_count += 1 if show_over_budget_uncategorized

      on_track_groups = if budget.initialized?
        filtered_groups_for(all_category_groups) { |budget_category| budget_category.visible_on_track? }
      else
        all_category_groups
      end

      show_on_track_uncategorized = all_category_groups.any? && (!budget.initialized? || uncategorized_budget_category.on_track?)
      on_track_count = visible_count_for(on_track_groups) { |budget_category| parent_visible_for_on_track?(budget, budget_category) }
      on_track_count += 1 if show_on_track_uncategorized
      visible_expenses_empty = on_track_count.zero?

      {
        uncategorized_budget_category: uncategorized_budget_category,
        visible_expenses_empty: visible_expenses_empty,
        over_budget_groups: over_budget_groups,
        show_over_budget_uncategorized: show_over_budget_uncategorized,
        over_budget_count: over_budget_count,
        on_track_groups: on_track_groups,
        show_on_track_uncategorized: show_on_track_uncategorized,
        on_track_count: on_track_count
      }
    end

    def parent_visible_for_on_track?(budget, budget_category)
      budget.initialized? ? budget_category.visible_on_track? : true
    end

    def filtered_groups_for(groups)
      groups.each_with_object([]) do |group, filtered_groups|
        visible_subcategories = group.budget_subcategories.select { |budget_category| yield(budget_category) }
        next unless yield(group.budget_category) || visible_subcategories.any?

        filtered_groups << BudgetCategory::Group.new(group.budget_category, visible_subcategories)
      end
    end

    def visible_count_for(groups)
      groups.sum do |group|
        (yield(group.budget_category) ? 1 : 0) + group.budget_subcategories.count
      end
    end
end
