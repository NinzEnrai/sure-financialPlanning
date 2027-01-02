class ExchangeRate < ApplicationRecord
  include Provided

  # Part of the cache key of every cached figure converted into the family
  # currency. Those keys follow entries and syncs, not the conversion rule, so
  # a change to the rule bumps this or old figures outlive the deploy.
  # "fx2": a missing rate leaves an amount out rather than counting it at 1.
  CONVERSION_CACHE_VERSION = "fx2"

  validates :from_currency, :to_currency, :date, :rate, presence: true
  validates :date, uniqueness: { scope: %i[from_currency to_currency] }
  validate :rate_must_convert_amounts, if: -> { rate.present? }

  # The request-scoped rate memo must not survive a rate being corrected in the
  # same request or test. Bulk upserts deliberately skip callbacks; they are
  # followed by a fresh balance calculation, not a same-request lookup.
  after_save :clear_request_exchange_rates
  after_destroy :clear_request_exchange_rates

  # A rate multiplies an amount into another currency, so only a finite,
  # positive number is usable. A zero turns every converted balance into zero
  # (we-promise/sure#1187); negative, NaN or infinite rates are just as wrong.
  #
  # The chk_exchange_rates_rate_positive database constraint enforces the same
  # rule for writes that skip validations, such as the importer's upsert_all.
  def self.valid_rate?(value)
    number = value.is_a?(Numeric) ? value : BigDecimal(value.to_s)
    number.finite? && number.positive?
  rescue ArgumentError, TypeError
    false
  end

  # SQL fragment for report queries: joins the nearest recorded rate for a
  # currency pair, preferring the most recent rate on or before `on_date` and
  # falling back to the next later one (weekends, holidays and providers that
  # only publish trading days have no exact-date row). The joined table exposes
  # one column, `rate`; callers pair it with COALESCE(site.rate, 1) where only
  # the app's last-resort fallback applies (a pair with no recorded rate at all).
  #
  # The three column arguments are SQL expressions supplied by the caller —
  # column references, literals or named bind parameters such as ":currency" —
  # never user input. The method exists so every report converts foreign money
  # the same way instead of drifting between exact-date and nearest-rate rules.
  def self.nearest_rate_join_sql(on_date:, from_currency:, to_currency:, as: "er")
    <<~SQL.squish
      LEFT JOIN LATERAL (
        SELECT COALESCE(
          (SELECT previous.rate FROM exchange_rates previous
           WHERE previous.from_currency = #{from_currency}
             AND previous.to_currency = #{to_currency}
             AND previous.date <= #{on_date}
           ORDER BY previous.date DESC LIMIT 1),
          (SELECT following.rate FROM exchange_rates following
           WHERE following.from_currency = #{from_currency}
             AND following.to_currency = #{to_currency}
             AND following.date > #{on_date}
           ORDER BY following.date ASC LIMIT 1)
        ) AS rate
      ) #{as} ON TRUE
    SQL
  end

  # Part of the cache key of figures that depend on which rates are stored: a
  # rate stored later can complete a total that left an amount out. Keeps the
  # fractional seconds so a rate stored within the same second as the previous
  # one still changes the key. Works on a scope too
  # (`where(to_currency: ...).updated_at_version`). It is deliberately not named
  # `cache_version`: on a relation that name resolves to Rails' collection
  # version, which also counts every matching row.
  def self.updated_at_version
    maximum(:updated_at)&.to_f
  end

  private
    def clear_request_exchange_rates
      if defined?(Current)
        Current.exchange_rates = nil
        Current.exchange_rate_batches = nil
      end
    end

    def rate_must_convert_amounts
      errors.add(:rate, :greater_than, count: 0) unless self.class.valid_rate?(rate)
    end
end
