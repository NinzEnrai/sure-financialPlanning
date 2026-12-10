# frozen_string_literal: true

# Counts only the things that genuinely need a human decision. The dashboard
# uses this to show one calm "Needs attention" card, or an explicit all-clear.
class Dashboard::Attention
  Item = Data.define(:key, :count)

  def initialize(family:, user:, entries:)
    @family = family
    @user = user
    @entries = entries
  end

  def items
    @items ||= [
      Item.new("uncategorized", entries.uncategorized_transactions.count),
      Item.new("bank_alerts", user&.admin? ? family.bank_alerts.needs_review.count : 0),
      Item.new("imports", family.imports.where(status: %w[failed revert_failed]).count),
      Item.new("recurring", family.recurring_transactions.where(status: "suggested").count)
    ].select { |item| item.count.positive? }
  end

  def total_count
    items.sum(&:count)
  end

  def all_clear?
    items.empty?
  end

  private
    attr_reader :family, :user, :entries
end
