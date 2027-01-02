module Family::KiteConnectable
  extend ActiveSupport::Concern

  included do
    # One Zerodha login per family. The unique index on kite_items.family_id
    # enforces that at the database level, so has_one is the honest shape here.
    # The has_many below is the relation the provider declaration framework
    # uses for list queries; the unique index still caps it at one row.
    has_one :kite_item, dependent: :destroy
    has_many :kite_items
  end

  def can_connect_kite?
    # Credentials are entered by the family (their own Kite Connect app), so no
    # environment-level app configuration gates this the way SnapTrade's
    # env-level OAuth does.
    true
  end
end
