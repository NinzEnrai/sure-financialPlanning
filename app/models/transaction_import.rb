class TransactionImport < Import
  # A bank export's posting date can differ by a day or two from the date a
  # provider recorded for the same transaction, so duplicate detection allows
  # a small window; amount and currency must still match exactly.
  DUPLICATE_DATE_WINDOW = 2

  def import!
    transaction do
      mappings.each(&:create_mappable!)

      @skipped_duplicates_count = 0
      new_transactions = []
      updated_entries = []
      claimed_entry_ids = Set.new # Track entries we've already claimed in this import

      rows.each_with_index do |row, index|
        mapped_account = if account
          account
        else
          mappings.accounts.mappable_for(row.account)
        end

        # Guard against nil account - this happens when an account name in CSV is not mapped
        if mapped_account.nil?
          row_number = index + 1
          account_name = row.account.presence || "(blank)"
          error_message = "Row #{row_number}: Account '#{account_name}' is not mapped to an existing account. " \
                         "Please map this account in the import configuration."
          errors.add(:base, error_message)
          raise Import::MappingError, error_message
        end

        category = mappings.categories.mappable_for(row.category)
        tags = row.tags_list.map { |tag| mappings.tags.mappable_for(tag) }.compact

        # Use account's currency when no currency column was mapped in CSV, with family currency as fallback
        effective_currency = currency_col_label.present? ? row.currency : (mapped_account.currency.presence || family.currency)

        adapter = Account::ProviderImportAdapter.new(mapped_account)
        duplicate_entry = find_duplicate_row(adapter, row, effective_currency, date_window: 0, claimed: claimed_entry_ids)
        if duplicate_entry.nil?
          # A provider (or an earlier import) may carry a posting date a day or
          # two off the bank export's date. Only those already-recorded rows
          # earn the window: a manual entry two days earlier is more likely a
          # separate purchase, so it must not silently swallow this row.
          window_match = find_duplicate_row(
            adapter, row, effective_currency, date_window: DUPLICATE_DATE_WINDOW, claimed: claimed_entry_ids
          )
          duplicate_entry = window_match if window_match && already_recorded_elsewhere?(window_match)
        end

        if duplicate_entry
          if already_recorded_elsewhere?(duplicate_entry)
            # A provider sync or an earlier upload already recorded this
            # transaction. Do not create a second copy and do not rewrite the
            # existing row: it may carry a provider id, notes or attachments.
            @skipped_duplicates_count += 1
            claimed_entry_ids.add(duplicate_entry.id)
          else
            # A plain manual entry: map the upload's data onto it instead of
            # creating a duplicate beside it (the original behaviour).
            duplicate_entry.transaction.category = category if category.present?
            duplicate_entry.transaction.tags = tags if tags.any?
            duplicate_entry.notes = row.notes if row.notes.present?
            duplicate_entry.import = self
            duplicate_entry.import_locked = true  # Protect from provider sync overwrites
            updated_entries << duplicate_entry
            claimed_entry_ids.add(duplicate_entry.id)
          end
        else
          # Create new transaction (no duplicate found)
          # Mark as import_locked to protect from provider sync overwrites
          new_transactions << Transaction.new(
            category: category,
            tags: tags,
            entry: Entry.new(
              account: mapped_account,
              date: row.date_iso,
              amount: row.signed_amount,
              name: row.name,
              currency: effective_currency,
              notes: row.notes,
              import: self,
              import_locked: true
            )
          )
        end
      end

      # Save updated entries first
      updated_entries.each do |entry|
        entry.transaction.save!
        entry.save!
      end

      # Bulk import new transactions
      Transaction.import!(new_transactions, recursive: true) if new_transactions.any?

      record_skipped_duplicates!
    end
  end

  def required_column_keys
    %i[date amount]
  end

  def column_keys
    base = %i[date amount name currency category tags notes]
    base.unshift(:account) if account.nil?
    base
  end

  def mapping_steps
    base = [ Import::CategoryMapping, Import::TagMapping ]
    base << Import::AccountMapping if account.nil?
    base
  end

  def selectable_amount_type_values
    return [] if entity_type_col_label.nil?

    csv_rows.map { |row| row[entity_type_col_label] }.uniq
  end

  def csv_template
    template = <<~CSV
      date*,amount*,name,currency,category,tags,account,notes
      2024-05-15,-45.99,Grocery Store,USD,Food,groceries|essentials,Checking Account,Monthly grocery run
      2024-05-16,1500.00,Salary,,Income,,Main Account,
      2024-05-17,-12.50,Coffee Shop,,,coffee,,
    CSV

    csv = CSV.parse(template, headers: true)
    csv.delete("account") if account.present?
    csv
  end

  private
    def find_duplicate_row(adapter, row, effective_currency, date_window:, claimed:)
      adapter.find_duplicate_transaction(
        date: row.date_iso,
        amount: row.signed_amount,
        currency: effective_currency,
        name: row.name,
        exclude_entry_ids: claimed,
        date_window: date_window,
        include_provider_entries: true,
        match_name: :normalized
      )
    end

    # Provider-synced entries (external_id) and entries another import already
    # owns are not this upload's to rewrite: they are already in the ledger.
    def already_recorded_elsewhere?(entry)
      entry.external_id.present? || (entry.import_id.present? && entry.import_id != id)
    end

    # Persist the count so the completed-import screen can tell the owner how
    # many rows were recognised as already recorded, and leave a support trail.
    def record_skipped_duplicates!
      return unless @skipped_duplicates_count.to_i.positive?

      update_columns(skipped_duplicates_count: @skipped_duplicates_count)
      DebugLogEntry.capture(
        category: "import",
        level: "info",
        message: "Transaction import skipped #{@skipped_duplicates_count} duplicate rows",
        source: "TransactionImport",
        family: family,
        metadata: { import_id: id, skipped_duplicates: @skipped_duplicates_count }
      )
    end
end
