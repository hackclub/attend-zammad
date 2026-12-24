# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Tells the Slack channel of a group about tickets that are opened in it or moved to it, wherever they come from.
module Ticket::AnnouncesToSlackGroupChannel
  extend ActiveSupport::Concern

  included do
    after_create :ticket_announce_to_slack_group_channel
    after_update :ticket_announce_to_slack_group_channel, if: :saved_change_to_group_id?
  end

  private

  # After the commit, so that the job finds the first article of a new ticket.
  def ticket_announce_to_slack_group_channel
    return if Setting.get('import_mode')
    return if SlackBot::GroupChannels.for(group_id).none?

    ticket_id = id
    moved     = !previously_new_record?

    self.class.current_transaction.after_commit { SlackGroupAnnouncementJob.perform_later(ticket_id, moved) }
  end
end
