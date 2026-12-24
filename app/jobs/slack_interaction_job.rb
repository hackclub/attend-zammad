# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class SlackInteractionJob < SlackJob
  def perform(channel_id, payload)
    channel = channel(channel_id)
    return if !channel

    SlackBot::Interaction.new(channel, payload).process
  end
end
