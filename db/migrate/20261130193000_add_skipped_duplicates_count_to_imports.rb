class AddSkippedDuplicatesCountToImports < ActiveRecord::Migration[8.1]
  # Rows the upload recognised as already recorded (same account, amount,
  # currency, near date and equivalent name) and therefore did not import.
  # Shown on the completed-import screen so the owner can see the upload did
  # not silently drop anything: it skipped rows that were already there.
  def change
    add_column :imports, :skipped_duplicates_count, :integer, default: 0, null: false
  end
end
