# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# The Slack channels that are told about new tickets of a group, set for each Slack app.
module SlackBot::GroupChannels
  Target = Data.define(:channel, :slack_channel_id)

  module_function

  def for(group_id)
    return [] if group_id.blank?

    Channel.in_area(SlackBot::AREA).active.filter_map do |channel|
      slack_channel_id = channel.options.dig(:group_channel_ids, group_id.to_s)
      Target.new(channel:, slack_channel_id:) if slack_channel_id.present?
    end
  end
end
