# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# The Slack side of one ticket: a thread in the help channel or in a direct message.
class SlackBot::Conversation
  # The message the thread hangs on was deleted. Slack would post a reply as a new message in the channel.
  class ThreadGoneError < StandardError
    def initialize
      super('The original Slack message was deleted, so there is no thread to reply in.')
    end

    def retryable?
      false
    end
  end

  attr_reader :ticket, :channel

  def self.for(ticket)
    return if ticket&.preferences&.dig(:slack, :thread_ts).blank?

    channel = Channel.in_area(SlackBot::AREA).find_by(id: ticket.preferences[:channel_id])
    return if !channel

    new(ticket, channel)
  end

  def initialize(ticket, channel)
    @ticket  = ticket
    @channel = channel
  end

  def api
    @api ||= SlackBot::Api.for_channel(channel)
  end

  def data
    ticket.preferences[:slack]
  end

  def channel_id
    data[:channel_id]
  end

  def thread_ts
    data[:thread_ts]
  end

  def requester_id
    data[:user_id]
  end

  def direct?
    data[:direct].present?
  end

  def permalink
    "#{channel.options.dig(:bot, :team_url).to_s.chomp('/')}/archives/#{channel_id}/p#{thread_ts.delete('.')}"
  end

  def closed?
    ticket.state.state_type.name == 'closed'
  end

  def post(text, blocks: nil, **)
    message = api.post_message(channel: channel_id, thread_ts:, text:, blocks:, **)
    return message if message.dig('message', 'thread_ts').present?

    api.call('chat.delete', { channel: channel_id, ts: message['ts'] })
    raise ThreadGoneError
  end

  # In a direct message nobody else is reading, and Slack drops ephemeral messages on a reload.
  def post_privately(user_id, text, blocks: nil)
    return post(text, blocks:) if direct?

    api.call('chat.postEphemeral', { channel: channel_id, thread_ts:, user: user_id, text:, blocks: })
  end

  def react(name)
    api.add_reaction(channel_id, thread_ts, name)
  end

  def unreact(name)
    api.remove_reaction(channel_id, thread_ts, name)
  end

  # Bookkeeping of the bot. It must neither fire triggers nor count as a change of the ticket.
  def remember(key, **values)
    ticket.with_lock do
      ticket.preferences[key] = (ticket.preferences[key] || {}).merge(values)
      ticket.update_columns(preferences: ticket.preferences) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
