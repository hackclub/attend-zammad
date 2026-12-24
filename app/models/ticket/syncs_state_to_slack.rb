# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Tells the Slack thread of a ticket when it gets resolved or reopened, wherever that happens.
module Ticket::SyncsStateToSlack
  extend ActiveSupport::Concern

  included do
    # Replaces the usual announcement: 'none', 'stale' or the URL of the GitHub issue that was closed.
    attr_accessor :slack_announcement

    after_update :ticket_note_state_change_for_slack
    after_commit :ticket_sync_state_to_slack, on: :update
  end

  private

  def ticket_note_state_change_for_slack
    return if !saved_change_to_state_id? || Setting.get('import_mode')
    return if preferences.dig(:slack, :thread_ts).blank?

    closed_ids = Ticket::State.by_category_ids(:closed)
    was_closed = closed_ids.include?(state_id_before_last_save)
    is_closed  = closed_ids.include?(state_id)
    return if was_closed == is_closed

    @slack_state_change = [is_closed ? 'resolved' : 'reopened', updated_by_id, slack_announcement]
  end

  def ticket_sync_state_to_slack
    return if !@slack_state_change

    change              = @slack_state_change
    @slack_state_change = nil

    SlackTicketStateJob.perform_later(id, *change)
  end
end
