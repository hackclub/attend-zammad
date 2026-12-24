# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

module Ticket::Article::EnqueueCommunicateSlackJob
  extend ActiveSupport::Concern

  included do
    after_create_commit :ticket_article_enqueue_communicate_slack_job
  end

  private

  def ticket_article_enqueue_communicate_slack_job
    return if Setting.get('import_mode')
    return if internal
    return if Ticket::Article::Type.lookup(id: type_id)&.name != SlackBot::ARTICLE_TYPE
    return if Ticket::Article::Sender.lookup(id: sender_id)&.name != 'Agent'

    # Replies of the team that were written on Slack.
    return if preferences.dig(:slack, :ts).present?

    CommunicateSlackJob.perform_later(id)
  end
end
