class CreateBankAlertIngestion < ActiveRecord::Migration[8.1]
  # Indian banks do not expose a public transaction feed to individuals. They do
  # send a transaction alert for every debit and credit, by SMS and usually by
  # email. This schema stores those raw alerts so the app can turn them into
  # transactions without a licensed account-aggregator, keep an audit trail of
  # what was parsed, and hold the per-family IMAP mailbox and the
  # sender-to-account mappings that make the import automatic.
  def change
    create_table :bank_alert_mailboxes do |t|
      t.references :family, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :email_address
      t.string :imap_host
      t.integer :imap_port, default: 993
      t.string :imap_username
      t.text :imap_password
      t.string :imap_folder, default: "INBOX", null: false
      t.boolean :use_ssl, default: true, null: false
      t.boolean :enabled, default: false, null: false
      t.string :ingest_token, null: false
      t.datetime :last_checked_at
      t.datetime :last_alert_at
      t.text :last_error
      t.timestamps
    end

    add_index :bank_alert_mailboxes, :ingest_token, unique: true

    create_table :bank_alert_account_mappings do |t|
      t.references :family, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :account, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :bank_key, null: false, default: "unknown"
      t.string :account_last4, null: false
      t.timestamps
    end

    add_index :bank_alert_account_mappings, %i[family_id bank_key account_last4],
              unique: true, name: "index_bank_alert_mappings_on_family_bank_last4"

    create_table :bank_alerts do |t|
      t.references :family, type: :uuid, null: false, foreign_key: true
      t.references :bank_alert_mailbox, null: true, foreign_key: { on_delete: :nullify }
      t.references :account, type: :uuid, null: true, foreign_key: { on_delete: :nullify }
      t.references :entry, type: :uuid, null: true, foreign_key: { on_delete: :nullify }

      t.string :external_id, null: false
      t.string :channel, null: false, default: "relay"
      t.string :sender
      t.string :subject
      t.text :body, null: false
      t.datetime :received_at

      t.string :bank_key, null: false, default: "unknown"
      t.string :direction
      t.decimal :amount, precision: 19, scale: 4
      t.string :currency, default: "INR", null: false
      t.date :occurred_on
      t.string :payee
      t.string :reference
      t.string :account_last4
      t.decimal :balance_after, precision: 19, scale: 4

      t.string :status, null: false, default: "pending"
      t.text :error
      t.jsonb :metadata, default: {}, null: false
      t.timestamps
    end

    add_index :bank_alerts, %i[family_id external_id], unique: true
    add_index :bank_alerts, %i[family_id status]
    add_index :bank_alerts, %i[family_id received_at]
  end
end
