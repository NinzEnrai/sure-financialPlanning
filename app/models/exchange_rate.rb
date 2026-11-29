class ExchangeRate < ApplicationRecord
  include Provided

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
