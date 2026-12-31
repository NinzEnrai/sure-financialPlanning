# frozen_string_literal: true

# Per-account permission checks for API controllers. `Account.accessible_by`
# includes every share, read-only ones included, so controllers that write
# must check the share permission separately, matching the web controllers'
# `require_account_permission!`.
module Api::V1::AccountAuthorization
  extend ActiveSupport::Concern

  private

    def account_writable_by_current_resource_owner?(account)
      account.permission_for(current_resource_owner).in?([ :owner, :full_control ])
    end

    def account_annotatable_by_current_resource_owner?(account)
      permission = account.permission_for(current_resource_owner)
      permission == :owner || permission.to_s.in?(AccountShare::ANNOTATE_PERMISSIONS)
    end

    def require_account_write_permission!(account)
      return true if account_writable_by_current_resource_owner?(account)

      render json: {
        error: "forbidden",
        message: "You do not have write access to this account"
      }, status: :forbidden
      false
    end

    def require_account_annotation_permission!(account)
      return true if account_annotatable_by_current_resource_owner?(account)

      render json: {
        error: "forbidden",
        message: "You do not have permission to modify this transaction"
      }, status: :forbidden
      false
    end
end
