# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Only the title and a link go to the channel: tickets of groups like safety can be private, the team reads them in Zammad.
class SlackGroupAnnouncementJob < SlackJob
  def perform(ticket_id, moved = false) # rubocop:disable Style/OptionalBooleanParameter
    ticket = Ticket.find_by(id: ticket_id)
    return if !ticket || Ticket::State.by_category_ids(:resolved).include?(ticket.state_id)

    SlackBot::GroupChannels.for(ticket.group_id).each do |target|
      announce(ticket, target, moved)
    end
  end

  private

  # Remembered per Slack channel, so that a retry or moving the ticket back and forth does not post it twice.
  def announce(ticket, target, moved)
    return if ticket.preferences.dig(:slack_group_announcements, target.slack_channel_id).present?

    text    = SlackBot::Copy.group_announcement(ticket.group.name_last, moved:)
    message = SlackBot::Api.for_channel(target.channel).post_message(channel: target.slack_channel_id, text:, blocks: blocks(ticket, text))

    remember(ticket, target.slack_channel_id, message['ts'])
  end

  def blocks(ticket, text)
    title   = SlackBot::Mrkdwn.escape(ticket.title)
    details = [source(ticket), "<#{SlackBot.ticket_url(ticket)}|Open in Zammad>"].compact

    [
      SlackBot::Blocks.section("*#{text}*\n<#{SlackBot.ticket_url(ticket)}|##{ticket.number}> #{title}"),
      SlackBot::Blocks.context(details.join(' · ')),
    ]
  end

  def source(ticket)
    article = ticket.articles.reorder(:id).first
    return if !article

    "Via #{SlackBot::Mrkdwn.escape(Ticket::Source.of(article))}"
  end

  def remember(ticket, slack_channel_id, timestamp)
    ticket.with_lock do
      announcements = (ticket.preferences[:slack_group_announcements] || {}).merge(slack_channel_id => timestamp)
      ticket.preferences[:slack_group_announcements] = announcements
      ticket.update_columns(preferences: ticket.preferences) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
