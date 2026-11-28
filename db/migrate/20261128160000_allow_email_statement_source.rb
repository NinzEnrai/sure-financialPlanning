class AllowEmailStatementSource < ActiveRecord::Migration[8.1]
  # Email-attached statements are stored with source "email" so the vault can
  # distinguish them from manual uploads.
  def change
    remove_check_constraint :account_statements, "source::text = 'manual_upload'::text", name: "chk_account_statements_source"
    add_check_constraint :account_statements,
                         "source::text = ANY (ARRAY['manual_upload'::text, 'email'::text])",
                         name: "chk_account_statements_source"
  end
end
