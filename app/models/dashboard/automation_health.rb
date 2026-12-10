# frozen_string_literal: true

# One-line automation health for the dashboard. It deliberately avoids exposing
# raw mailbox credentials: only configuration state, last check time and the
# latest short error.
class Dashboard::AutomationHealth
  State = Data.define(:key, :last_checked_at, :error)

  def initialize(family:)
    @family = family
  end

  def state
    @state ||= begin
      mailbox = family.bank_alert_mailbox
      if mailbox.nil? || !mailbox.configured?
        State.new(key: :not_configured, last_checked_at: nil, error: nil)
      elsif mailbox.last_error.present?
        State.new(key: :error, last_checked_at: mailbox.last_checked_at, error: mailbox.last_error)
      elsif mailbox.last_checked_at.present?
        State.new(key: :healthy, last_checked_at: mailbox.last_checked_at, error: nil)
      else
        State.new(key: :pending, last_checked_at: nil, error: nil)
      end
    end
  end

  def healthy?
    state.key == :healthy
  end

  def last_checked_at
    state.last_checked_at
  end

  def error
    state.error
  end

  private
    attr_reader :family
end
