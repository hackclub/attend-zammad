# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class Service::Ticket::Article::Type::SlackMessage::Deliver < Service::Ticket::Article::Type::BaseDeliver
  private

  def channel_adapter
    SlackBot::ADAPTER
  end

  def conversation
    @conversation ||= SlackBot::Conversation.for(ticket)
  end

  def check_channel!
    super

    error!(message: "Channel.find(#{channel.id}) is not active!") if !channel.active
    error!(message: "Can't find a Slack thread in ticket.preferences for Ticket.find(#{ticket.id})") if !conversation
  end

  def deliver_arguments
    { article:, conversation: }
  end

  def handle_deliver_result
    article.to = conversation.direct? ? SlackBot::Person.name_of(channel, conversation.requester_id) : "##{channel.options[:help_channel_name]}"
    return if !result

    article.message_id = SlackBot.message_id(conversation.channel_id, result)
  end
end
