class AddStatementImportsToBankMailboxes < ActiveRecord::Migration[8.1]
  # Monthly e-statements replace the phone-relay experiment: the owner's bank
  # does not send transaction alerts, it emails a password-protected PDF once a
  # month. The relay token can go; the mailbox needs the PDF password and each
  # generated import needs to remember it for AI extraction.
  def change
    remove_column :bank_alert_mailboxes, :ingest_token, :string

    add_column :bank_alert_mailboxes, :statement_password, :text
    add_column :imports, :pdf_password, :text
  end
end
