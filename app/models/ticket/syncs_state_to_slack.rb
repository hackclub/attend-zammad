# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Tells the Slack thread of a ticket when it gets resolved or reopened, wherever that happens.
module Ticket::SyncsStateToSlack
  extend ActiveSupport::Concern

  included do
    # Replaces the usual announcement: 'none', 'stale' or the URL of the GitHub issue that was closed.
    attr_accessor :slack_announcement

    after_update :ticket_sync_state_to_slack
  end

  private

  # The job is tied to the transaction, not to this instance: when the same ticket is saved again through
  # another instance in the same transaction, as an article does with its ticket when an agent answers
  # and closes at once, Rails runs after_commit only on the instance saved last.
  def ticket_sync_state_to_slack
    return if !saved_change_to_state_id? || Setting.get('import_mode')
    return if preferences.dig(:slack, :thread_ts).blank?

    closed_ids = Ticket::State.by_category_ids(:closed)
    was_closed = closed_ids.include?(state_id_before_last_save)
    is_closed  = closed_ids.include?(state_id)
    return if was_closed == is_closed

    change = [id, is_closed ? 'resolved' : 'reopened', updated_by_id, slack_announcement]

    self.class.current_transaction.after_commit { SlackTicketStateJob.perform_later(*change) }
  end
end
