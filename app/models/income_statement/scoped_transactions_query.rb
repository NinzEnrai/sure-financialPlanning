# SQL building blocks shared by the IncomeStatement query classes
# (Totals, DailyExpenseTotals, FamilyStats, CategoryStats). Each class keeps
# its own SELECT/FROM/GROUP BY, but the scoping fragments - which rows count
# as reportable transactions and how amounts convert to the family
# currency - live here so every income statement number on the dashboard is
# computed the same way.
#
# Fragments are parameterized by `t`, the alias the calling query gives its
# transactions table or scope subquery, and assume the entry and account
# aliases (`ae`, `a`). The including class must set `@family`.
module IncomeStatement::ScopedTransactionsQuery
  private
    # Contributions and loan payments are cash outflows whatever their
    # sign, so they classify as expense; other negative amounts classify as
    # income. A family that does not count investing as spending gets its
    # contributions classified as 'investment' instead, which keeps them out
    # of income and expense totals while still letting callers sum them.
    def classification_sql(t)
      contribution = @family.investment_contributions_as_spending? ? "expense" : "investment"
      "CASE WHEN #{t}.kind = 'investment_contribution' THEN '#{contribution}' WHEN #{t}.kind = 'loan_payment' THEN 'expense' WHEN ae.amount < 0 THEN 'income' ELSE 'expense' END"
    end

    # Entry amount converted to the family currency at the day's exchange
    # rate. Contribution/loan-payment outflows are flipped positive so they
    # add to expense totals.
    def converted_amount_sql(t)
      "CASE WHEN #{t}.kind IN ('investment_contribution', 'loan_payment') THEN ABS(ae.amount * COALESCE(er.rate, 1)) ELSE ae.amount * COALESCE(er.rate, 1) END"
    end

    def entries_join_sql(t)
      "JOIN entries ae ON ae.entryable_id = #{t}.id AND ae.entryable_type = 'Transaction'"
    end

    def accounts_join_sql
      "JOIN accounts a ON a.id = ae.account_id"
    end

    # The nearest recorded rate, preferring one on or before the entry date and
    # falling back to the next later rate (weekends, holidays and providers that
    # publish only trading days have no exact-date row). This mirrors the
    # balance-sheet series query, so a report total and the chart behind it use
    # the same rate. A pair with no recorded rate at all still falls back to 1
    # in converted_amount_sql; ExchangeRate::Importer backfills gaps with the
    # last known rate, so that case means the pair was never synced.
    def exchange_rates_join_sql
      <<~SQL.chomp
        LEFT JOIN LATERAL (
          SELECT COALESCE(
            (SELECT rate.rate
             FROM exchange_rates rate
             WHERE rate.from_currency = ae.currency
               AND rate.to_currency = :target_currency
               AND rate.date <= ae.date
             ORDER BY rate.date DESC
             LIMIT 1),
            (SELECT rate.rate
             FROM exchange_rates rate
             WHERE rate.from_currency = ae.currency
               AND rate.to_currency = :target_currency
               AND rate.date > ae.date
             ORDER BY rate.date ASC
             LIMIT 1)
          ) AS rate
        ) er ON TRUE
      SQL
    end

    # Investment activity rows that move money within a portfolio
    # (transfers, sweeps, exchanges) are neither income nor expenses.
    def investment_activity_label_sql(t)
      <<~SQL.chomp
        AND (
          #{t}.investment_activity_label IS NULL
          OR #{t}.investment_activity_label NOT IN ('Transfer', 'Sweep In', 'Sweep Out', 'Exchange')
        )
      SQL
    end

    def budget_excluded_kinds_sql
      @budget_excluded_kinds_sql ||= Transaction::BUDGET_EXCLUDED_KINDS.map { |k| "'#{k}'" }.join(", ")
    end

    def pending_providers_sql(t = "t")
      Transaction.pending_providers_sql(t)
    end

    # Tax-advantaged accounts (401k, IRA, HSA, etc.) are retirement savings,
    # not daily expenses, so they're excluded from budget calculations.
    def exclude_tax_advantaged_sql
      ids = @family.tax_advantaged_account_ids
      return "" if ids.empty?
      "AND a.id NOT IN (:tax_advantaged_account_ids)"
    end

    # Named-parameter account scoping, for queries bound with sql_params.
    def include_finance_accounts_sql
      return "" if @included_account_ids.nil?
      "AND a.id IN (:included_account_ids)"
    end

    # Inlined account scoping, for queries built with sanitize_sql.
    def scope_to_account_ids_sql
      return "" if @account_ids.nil?
      ActiveRecord::Base.sanitize_sql([ "AND a.id IN (?)", @account_ids ])
    end

    # Bind params every income statement query needs; classes merge their
    # extras (date range, interval, account ids) on top.
    def base_sql_params(extra = {})
      { target_currency: @family.currency, family_id: @family.id }.merge(extra).tap do |params|
        ids = @family.tax_advantaged_account_ids
        params[:tax_advantaged_account_ids] = ids if ids.present?
      end
    end

    def validate_date_range!
      unless @date_range.is_a?(Range)
        raise ArgumentError, "date_range must be a Range, got #{@date_range.class}"
      end

      unless @date_range.begin.respond_to?(:to_date) && @date_range.end.respond_to?(:to_date)
        raise ArgumentError, "date_range must contain date-like objects"
      end
    end
end
