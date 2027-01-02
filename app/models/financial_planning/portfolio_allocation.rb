# How the invested money is split, and whether one position is large enough to
# decide the outcome on its own.
#
# The roll-up itself belongs to InvestmentStatement (one security per row across
# accounts, weights against the portfolio so cash is the residual). This class
# only adds the advisory framing: concentration bands, the cash share, and a
# grouping by asset class where the securities carry one.
#
# Thresholds are practitioner heuristics, not rules: a single position above
# 20% of the invested portfolio is commonly flagged as over-concentrated, and
# 10% is where a holding starts to be worth checking.
class FinancialPlanning::PortfolioAllocation
  CONCENTRATION_WATCH_PCT = 10
  CONCENTRATION_ATTENTION_PCT = 20

  AssetClass = Data.define(:key, :amount, :percent) do
    def amount_money(currency)
      Money.new(amount, currency)
    end
  end

  attr_reader :family, :user

  def initialize(family, user: nil, investment_statement: nil)
    @family = family
    @user = user || Current.user
    @investment_statement = investment_statement
  end

  def allocation
    # Upstream appends the account's cash as a security-less row to
    # InvestmentStatement#allocation. The advisory card treats cash as the
    # residual against portfolio_value instead, so keep only real positions.
    @allocation ||= investment_statement.allocation.select { |row| row.security.present? }
  end

  def empty?
    allocation.empty?
  end

  def top_holdings(limit: 5)
    allocation.first(limit)
  end

  def largest_holding
    allocation.max_by(&:weight)
  end

  def largest_weight
    largest_holding&.weight
  end

  def concentration_status
    return :unknown if empty?

    weight = largest_weight.to_f
    return :attention if weight >= CONCENTRATION_ATTENTION_PCT
    return :watch if weight >= CONCENTRATION_WATCH_PCT

    :good
  end

  def invested_total
    @invested_total ||= allocation.sum { |row| row.amount.amount }.round(2)
  end

  def invested_total_money
    Money.new(invested_total, currency)
  end

  def portfolio_value
    investment_statement.portfolio_value
  end

  def cash_total
    @cash_total ||= [ portfolio_value - invested_total, 0 ].max.round(2)
  end

  def cash_total_money
    Money.new(cash_total, currency)
  end

  def cash_percent
    return nil unless portfolio_value.positive?

    @cash_percent ||= ((cash_total / portfolio_value) * 100).round(1)
  end

  def risk_profile
    planning_setting.risk_profile
  end

  def equity_percent
    equity = asset_classes.find { |group| group.key == "equity" }
    equity&.percent
  end

  # The profile's conventional equity range, or nil when no profile is set.
  def equity_target_range
    config = planning_setting.risk_profile_config
    return nil if config.nil?

    config[:equity_min]..config[:equity_max]
  end

  # Only meaningful when a profile and a measurable equity share both exist.
  # Within ten points of the range is a watch; further out is attention. The
  # card explains it as a range, not a target to hit exactly.
  def equity_status
    return :unknown if equity_target_range.nil? || equity_percent.nil?

    range = equity_target_range
    return :good if range.cover?(equity_percent)

    distance = equity_percent < range.begin ? range.begin - equity_percent : equity_percent - range.end
    distance <= 10 ? :watch : :attention
  end

  # The middle of the profile's equity range: the conventional anchor a
  # rebalancing plan moves toward. The plan is deliberately tax-unaware and is
  # never executed by the app.
  def risk_target_equity_percent
    range = equity_target_range
    return nil if range.nil?

    ((range.begin + range.end) / 2.0).round(1)
  end

  def equity_drift_percent
    return nil if equity_percent.nil? || risk_target_equity_percent.nil?

    (equity_percent - risk_target_equity_percent).round(1)
  end

  def rebalance_direction
    return nil if equity_drift_percent.nil? || equity_drift_percent.zero?

    equity_drift_percent.positive? ? :trim_equity : :add_equity
  end

  def rebalance_amount
    return nil if equity_drift_percent.nil? || portfolio_value.to_d.zero?

    ((equity_drift_percent.abs / 100) * portfolio_value).round(2)
  end

  # Only outside the band does the plan suggest moving, and only when there is
  # something to move. Inside the band the whole point of bands is to do nothing.
  def rebalance_plan?
    %i[watch attention].include?(equity_status) && rebalance_amount.present? && rebalance_amount.positive?
  end

  # Grouped by the security's asset class; anything without one is grouped as
  # "unclassified" rather than being dropped. Percentages are shares of the
  # whole portfolio value, so cash stays a residual and the equity share here
  # is measured on the same basis as #cash_percent and #rebalance_amount.
  def asset_classes
    return @asset_classes if defined?(@asset_classes)
    return @asset_classes = [] if invested_total.zero? || portfolio_value.to_d <= 0

    @asset_classes = allocation
      .group_by { |row| row.security.asset_class.presence || "unclassified" }
      .map do |key, rows|
        amount = rows.sum { |row| row.amount.amount }.round(2)
        AssetClass.new(key: key, amount: amount, percent: ((amount / portfolio_value) * 100).round(1))
      end
      .sort_by { |group| -group.amount }
  end

  private
    def planning_setting
      @planning_setting ||= family.planning_setting || family.build_planning_setting
    end

    def investment_statement
      @investment_statement ||= family.investment_statement(user: user)
    end

    def currency
      family.currency
    end
end
