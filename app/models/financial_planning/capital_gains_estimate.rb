# A per-person capital-gains estimate for the current financial year, built on
# the FIFO lot engine and the realised-gains conversion.
#
# It estimates the TAXABLE gain, not the tax. Rates are deliberately not
# applied: the app's own notes say current-year Indian rates must be re-checked
# against the Finance Act before any figure ships, and a stale rate quoted as
# fact is worse than no rate. What this does apply are the mechanics that decide
# the taxable amount:
#
#   * the tax unit is a person (account owner), because tax is assessed per PAN;
#     accounts with no owner are grouped as unassigned rather than folded into
#     someone else's return;
#   * short-term losses offset short-term gains first, then long-term gains;
#   * long-term losses offset only long-term gains;
#   * the listed-equity long-term exemption, only for an Indian household, is
#     applied after set-off and only to what remains;
#   * unusable losses are reported as carried forward, never netted away.
#
# The listed-equity 365-day threshold comes from RealisedGains. Debt funds,
# unlisted shares and foreign shares have different rules; that limitation is
# stated on the card and belongs to the eventual tax estimate, not here.
class FinancialPlanning::CapitalGainsEstimate
  LTCG_EXEMPTION = BigDecimal("125000")

  OwnerEstimate = Data.define(
    :owner, :realised_gains, :short_term, :long_term, :slab_gain, :exemption_used,
    :short_term_taxable, :long_term_taxable, :slab_taxable, :carried_forward_loss,
    :unknown_count, :unconverted_count
  ) do
    def sales_count
      realised_gains.rows.size
    end
  end

  attr_reader :family, :user, :as_of

  def initialize(family, user: nil, as_of: Date.current, tax_readiness: nil, tax_lots: nil)
    @family = family
    @user = user || Current.user
    @as_of = as_of.to_date
    @tax_readiness = tax_readiness
    @tax_lots = tax_lots
  end

  def estimates
    @estimates ||= accounts_by_owner.map do |owner_id, account_ids|
      build_estimate(owner_id, account_ids)
    end
  end

  def any?
    estimates.any? { |estimate| !estimate.realised_gains.empty? }
  end

  def apply_exemption?
    family.country.to_s.upcase == "IN"
  end

  def exemption_limit
    apply_exemption? ? LTCG_EXEMPTION : BigDecimal("0")
  end

  def financial_year_label
    readiness.financial_year_label
  end

  def total_taxable
    estimates.sum do |estimate|
      estimate.short_term_taxable + estimate.long_term_taxable + estimate.slab_taxable
    end.round(2)
  end

  def total_taxable_money
    Money.new(total_taxable, family.currency)
  end

  # Sales the RealisedGains engine could not convert to the family currency.
  # They are excluded from the taxable figures, so the card has to say so.
  def unconverted_count
    estimates.sum(&:unconverted_count)
  end

  private
    def build_estimate(owner_id, account_ids)
      gains = FinancialPlanning::RealisedGains.new(
        family, user: user, as_of: as_of, account_ids: account_ids,
        tax_lots: shared_tax_lots_for(account_ids), tax_readiness: readiness
      )
      short = gains.short_term_gain.to_d
      long = gains.long_term_gain.to_d

      short_gain = [ short, 0 ].max
      long_gain = [ long, 0 ].max
      short_loss = [ -short, 0 ].max
      long_loss = [ -long, 0 ].max

      short_loss_used = [ short_loss, long_gain ].min
      long_gain_after_setoff = long_gain - short_loss_used
      short_loss_left = short_loss - short_loss_used

      # 112A applies only to listed equity; other long-term asset classes
      # (foreign shares, unlisted, gold, property) are taxable without it.
      exemption_used = [
        long_gain_after_setoff,
        [ gains.listed_equity_long_term_gain, 0 ].max,
        exemption_limit
      ].min
      long_term_taxable = long_gain_after_setoff - exemption_used

      # Debt-fund gains are taxed at the holder's slab rate whenever sold, so
      # they sit outside the short/long set-off and get no exemption. A slab
      # loss is kept as a carried-forward figure rather than nets against
      # capital gains of another character.
      slab = gains.slab_gain.to_d
      slab_taxable = [ slab, 0 ].max
      slab_loss = [ -slab, 0 ].max

      OwnerEstimate.new(
        owner: owners[owner_id],
        realised_gains: gains,
        short_term: short,
        long_term: long,
        slab_gain: slab,
        exemption_used: exemption_used,
        short_term_taxable: short_gain,
        long_term_taxable: long_term_taxable,
        slab_taxable: slab_taxable,
        carried_forward_loss: short_loss_left + long_loss + slab_loss,
        unknown_count: gains.unknown_count,
        unconverted_count: gains.unconverted_count
      )
    end

    def accounts_by_owner
      visible_accounts.group_by(&:owner_id).transform_values { |accounts| accounts.map(&:id) }
    end

    # The controller already builds a family-wide FIFO engine for the other
    # tax cards. Reuse it when the owner's accounts are exactly that same set;
    # with two owners each needs its own scope, so this stays a no-op then.
    def shared_tax_lots_for(account_ids)
      return nil unless @tax_lots
      return nil unless @tax_lots.as_of == as_of

      owner_ids = account_ids.map(&:to_s).sort
      engine_ids = @tax_lots.account_ids.map(&:to_s).sort
      owner_ids == engine_ids ? @tax_lots : nil
    end

    def owners
      @owners ||= User.where(id: visible_accounts.distinct.pluck(:owner_id).compact).index_by(&:id)
    end

    # Same tenancy rule as the rest of the planning page: a member sees only
    # their own and shared accounts, never another member's unshared ones.
    def visible_accounts
      user ? family.accounts.visible.accessible_by(user) : family.accounts.visible
    end

    def readiness
      @readiness ||= @tax_readiness || FinancialPlanning::TaxReadiness.new(family, user: user)
    end
end
