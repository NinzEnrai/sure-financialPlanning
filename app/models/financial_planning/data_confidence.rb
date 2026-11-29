# What is missing behind the numbers on this page? An advisory figure is only
# as trustworthy as its inputs, and a confident-looking return built on a stale
# price or a missing exchange rate is worse than no figure at all.
#
# Each check names the input, how many items are affected, and how many there
# were in total. The statuses are about trust, not performance: :attention for
# something that actively distorts a figure (a missing FX rate), :watch for a
# gap that limits what can be computed (no purchase dates, stale prices), and
# :good when there is nothing to report. Nothing here changes a number; the
# panel exists so the household can see the edge of what Sure knows.
class FinancialPlanning::DataConfidence
  Check = Data.define(:key, :status, :count, :total)

  # The nightly price job keeps trading days fresh; a week allows for a long
  # weekend plus a missed run before a price is called stale.
  STALE_PRICE_DAYS = 7

  # Diagnostics, not ledger figures: a couple of minutes of staleness while
  # someone edits an account is acceptable, and caching avoids re-running the
  # same price/holding scans every time the planning page is opened. The cache
  # key carries the family's data versions, so a real change busts it.
  CACHE_TTL = 2.minutes

  attr_reader :family, :user

  def initialize(family, user: nil)
    @family = family
    @user = user || Current.user
  end

  def checks
    @checks ||= Rails.cache.fetch(cache_key, expires_in: CACHE_TTL) do
      [
        exchange_rate_check,
        price_history_check,
        purchase_date_check,
        classification_check,
        excluded_accounts_check
      ]
    end
  end

  def issue_count
    checks.count { |check| check.status != :good }
  end

  def attention_count
    checks.count { |check| check.status == :attention }
  end

  def healthy?
    issue_count.zero?
  end

  def held_security_ids
    @held_security_ids ||= Holding.where(account_id: account_ids).distinct.pluck(:security_id)
  end

  def account_ids
    @account_ids ||= account_scope.pluck(:id)
  end

  private
    def exchange_rate_check
      foreign = accounts.map(&:currency).uniq.reject { |code| code == family.currency }
      return Check.new(key: :exchange_rates, status: :good, count: 0, total: 0) if foreign.empty?

      # Conversions use the exact rate or a nearby cached one (providers store
      # the last trading day); the readiness check must use the same window or
      # it flags every weekend/holiday as missing.
      known = ExchangeRate
        .where(from_currency: foreign, to_currency: family.currency, date: (Date.current - 5.days)..Date.current)
        .distinct.pluck(:from_currency)
      missing = foreign - known

      Check.new(
        key: :exchange_rates,
        status: missing.any? ? :attention : :good,
        count: missing.size,
        total: foreign.size
      )
    end

    def price_history_check
      ids = held_security_ids
      return Check.new(key: :price_history, status: :good, count: 0, total: 0) if ids.empty?

      cutoff = STALE_PRICE_DAYS.days.ago.to_date
      latest = Security::Price.where(security_id: ids).group(:security_id).maximum(:date)
      stale = ids.count { |security_id| latest[security_id].nil? || latest[security_id] < cutoff }

      Check.new(
        key: :price_history,
        status: stale.zero? ? :good : :watch,
        count: stale,
        total: ids.size
      )
    end

    def purchase_date_check
      ids = held_security_ids
      return Check.new(key: :purchase_dates, status: :good, count: 0, total: 0) if ids.empty?

      traded = Trade
        .where(id: Entry.where(account_id: account_ids, entryable_type: "Trade", excluded: false).select(:entryable_id))
        .distinct.pluck(:security_id)
      missing = ids - traded

      Check.new(
        key: :purchase_dates,
        status: missing.empty? ? :good : :watch,
        count: missing.size,
        total: ids.size
      )
    end

    def classification_check
      ids = held_security_ids
      return Check.new(key: :classification, status: :good, count: 0, total: 0) if ids.empty?

      unclassified = Security.where(id: ids)
        .where("asset_class IS NULL OR asset_class = '' OR classification_source IS NULL OR classification_source = ''")
        .count

      Check.new(
        key: :classification,
        status: unclassified.zero? ? :good : :watch,
        count: unclassified,
        total: ids.size
      )
    end

    def excluded_accounts_check
      excluded = account_scope.where(exclude_from_reports: true).count

      Check.new(
        key: :excluded_accounts,
        status: excluded.zero? ? :good : :watch,
        count: excluded,
        total: nil
      )
    end

    def accounts
      @accounts ||= account_scope.to_a
    end

    # Account sharing is part of Sure's tenancy model: a member must not see
    # another member's unshared accounts through a planning card. Fall back to
    # the family scope only when there is no user (background jobs).
    def account_scope
      user ? family.accounts.visible.accessible_by(user) : family.accounts.visible
    end

    def cache_key
      [
        "financial_planning", "data_confidence", "v1",
        family.id, user&.id, Date.current,
        family.entries_cache_version,
        family.accounts_status_version,
        Security.maximum(:updated_at)&.to_i,
        Security::Price.maximum(:updated_at)&.to_i,
        Holding.maximum(:updated_at)&.to_i,
        ExchangeRate.maximum(:updated_at)&.to_i
      ]
    end
end
