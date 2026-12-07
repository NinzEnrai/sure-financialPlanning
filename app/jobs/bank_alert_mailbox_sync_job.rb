# frozen_string_literal: true

# Scheduled every few minutes by config/schedule.yml. With an id it checks one
# mailbox (the settings page's "Check now" button); without one it checks every
# enabled mailbox, which is what the cron tick calls.
class BankAlertMailboxSyncJob < ApplicationJob
  queue_as :scheduled

  def perform(mailbox_id = nil)
    return unless FeatureFlags.bank_alert_email?

    mailboxes = BankAlertMailbox.where(enabled: true)
    mailboxes = mailboxes.where(id: mailbox_id) if mailbox_id.present?

    mailboxes.find_each do |mailbox|
      next unless mailbox.configured?

      BankAlert::MailboxSync.new(mailbox).call
    end
  end
end
