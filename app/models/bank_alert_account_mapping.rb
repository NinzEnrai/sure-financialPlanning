# frozen_string_literal: true

# Remembers that alerts from one bank account (identified by the last four
# digits the bank prints) belong to one Sure account. The mapping is created the
# first time the owner assigns an unmatched alert, and is reused for every later
# alert from the same bank + last-4 pair.
class BankAlertAccountMapping < ApplicationRecord
  belongs_to :family
  belongs_to :account

  validates :account_last4, presence: true, format: { with: /\A\d{4}\z/ }
  validates :bank_key, presence: true
  validates :account_id, uniqueness: { scope: %i[family_id bank_key account_last4] }

  validate :account_belongs_to_family

  private
    def account_belongs_to_family
      return if account.blank? || family.blank?
      return if account.family_id == family_id

      errors.add(:account, "must belong to the same family")
    end
end
