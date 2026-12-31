require "test_helper"

class Valuation::NameTest < ActiveSupport::TestCase
  CASES = [
    # Opening anchor
    [ "generates opening anchor name for Property", "opening_anchor", "Property", "Original purchase price" ],
    [ "generates opening anchor name for Loan", "opening_anchor", "Loan", "Original principal" ],
    [ "generates opening anchor name for Investment", "opening_anchor", "Investment", "Opening account value" ],
    [ "generates opening anchor name for Vehicle", "opening_anchor", "Vehicle", "Original purchase price" ],
    [ "generates opening anchor name for Crypto", "opening_anchor", "Crypto", "Opening account value" ],
    [ "generates opening anchor name for OtherAsset", "opening_anchor", "OtherAsset", "Opening account value" ],
    [ "generates opening anchor name for other account types", "opening_anchor", "Depository", "Opening balance" ],
    # Current anchor
    [ "generates current anchor name for Property", "current_anchor", "Property", "Current market value" ],
    [ "generates current anchor name for Loan", "current_anchor", "Loan", "Current loan balance" ],
    [ "generates current anchor name for Investment", "current_anchor", "Investment", "Current account value" ],
    [ "generates current anchor name for Vehicle", "current_anchor", "Vehicle", "Current market value" ],
    [ "generates current anchor name for Crypto", "current_anchor", "Crypto", "Current account value" ],
    [ "generates current anchor name for OtherAsset", "current_anchor", "OtherAsset", "Current account value" ],
    [ "generates current anchor name for other account types", "current_anchor", "Depository", "Current balance" ],
    # Reconciliation
    [ "generates recon name for Property", "reconciliation", "Property", "Manual value update" ],
    [ "generates recon name for Investment", "reconciliation", "Investment", "Manual value update" ],
    [ "generates recon name for Vehicle", "reconciliation", "Vehicle", "Manual value update" ],
    [ "generates recon name for Crypto", "reconciliation", "Crypto", "Manual value update" ],
    [ "generates recon name for OtherAsset", "reconciliation", "OtherAsset", "Manual value update" ],
    [ "generates recon name for Loan", "reconciliation", "Loan", "Manual principal update" ],
    [ "generates recon name for other account types", "reconciliation", "Depository", "Manual balance update" ]
  ].freeze

  CASES.each do |name, kind, accountable_type, expected|
    test name do
      assert_equal expected, Valuation::Name.new(kind, accountable_type).to_s
    end
  end
end
