# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Shows the state of a ticket in its thread and in the channel of the team.
class SlackBot::StateSync
  OPEN     = 'thinking_face'.freeze
  RESOLVED = 'white_check_mark'.freeze

  attr_reader :conversation, :ticket

  def initialize(conversation)
    @conversation = conversation
    @ticket       = conversation.ticket
  end

  # Every step is remembered, so that a retry after an error does not repeat the ones before.
  def opened
    data = conversation.data

    announce_to_team if data[:team_ts].blank?

    if data[:welcome_ts].blank?
      message = conversation.post(welcome, blocks: welcome_blocks)
      conversation.remember(:slack, welcome_ts: message['ts'])
    end

    decorate { conversation.react(OPEN) }
  end

  def resolved(actor:, announcement: nil)
    return if !conversation.closed? || conversation.data[:resolved]

    if announcement != 'none'
      text = resolved_text(actor, announcement)
      conversation.post(text, blocks: [
                          SlackBot::Blocks.section(text),
                          SlackBot::Blocks.actions(SlackBot::Blocks.button(SlackBot::Copy::REOPEN_BUTTON, SlackBot::Blocks::REOPEN, ticket.id)),
                        ])
    end

    conversation.remember(:slack, resolved: true)

    decorate { conversation.react(RESOLVED) }
    decorate { conversation.unreact(OPEN) }
    decorate { retract_from_team }
  end

  def reopened(actor:)
    return if conversation.closed? || !conversation.data[:resolved]

    conversation.post(SlackBot::Copy.reopened(actor))
    conversation.remember(:slack, resolved: false)

    decorate { conversation.unreact(RESOLVED) }
    decorate { conversation.react(OPEN) }
    decorate { announce_to_team(reopened_by: actor) }
  end

  private

  # Reactions and the message to the team are not worth repeating the whole job for.
  def decorate
    yield
  rescue SlackBot::Api::Error => e
    Rails.logger.error "Ticket #{ticket.id}: #{e.message}"
  end

  def welcome
    @welcome ||= begin
      name = SlackBot::Person.name_of(conversation.channel, conversation.requester_id) || ticket.customer.firstname

      SlackBot::Copy.welcome(name, first_time: earlier_tickets.none?, direct: conversation.direct?)
    end
  end

  def welcome_blocks
    [
      SlackBot::Blocks.section(welcome),
      SlackBot::Blocks.actions(
        SlackBot::Blocks.button(SlackBot::Copy::RESOLVE_BUTTON, SlackBot::Blocks::RESOLVE, ticket.id, style: 'primary'),
        (SlackBot::Blocks.button(SlackBot::Copy::NEW_TICKET_BUTTON, SlackBot::Blocks::NEW_TICKET, ticket.id) if conversation.direct?),
      ),
      SlackBot::Blocks.context("<#{SlackBot.ticket_url(ticket)}|backend> (for support team)."),
    ]
  end

  def earlier_tickets
    Ticket.where(customer_id: ticket.customer_id, id: ...ticket.id)
  end

  def resolved_text(actor, announcement)
    return SlackBot::Copy.stale(conversation) if announcement == 'stale'

    issue = SlackBot::GitHubIssues.issue_in(announcement)
    return SlackBot::Copy.resolved_by_issue(issue.url, issue.name, conversation) if issue

    SlackBot::Copy.resolved(actor, conversation)
  end

  def announce_to_team(reopened_by: nil)
    channel_id = conversation.channel.options[:tickets_channel_id]
    return if channel_id.blank?

    message = conversation.api.post_message(channel: channel_id, text: team_text(reopened_by), blocks: team_blocks(reopened_by))
    conversation.remember(:slack, team_ts: message['ts'], team_channel_id: message['channel'])
  end

  def retract_from_team
    data = conversation.data
    return if data[:team_ts].blank?

    conversation.api.call('chat.delete', { channel: data[:team_channel_id], ts: data[:team_ts] })
    conversation.remember(:slack, team_ts: nil)
  end

  def team_text(reopened_by)
    "#{reopened_by ? 'Reopened ticket' : 'New question'} from <@#{conversation.requester_id}>"
  end

  # Direct messages are private, the team reads those in Zammad.
  def team_blocks(reopened_by)
    count = earlier_tickets.count
    links = ["<#{SlackBot.ticket_url(ticket)}|Open in Zammad>"]
    links << "<#{conversation.permalink}|View thread>" if !conversation.direct?

    by = if reopened_by
           "Reopened by #{reopened_by}. Originally submitted by <@#{conversation.requester_id}>."
         else
           "Submitted by <@#{conversation.requester_id}>. They have #{count} past #{'ticket'.pluralize(count)}."
         end

    [
      SlackBot::Blocks.section(conversation.direct? ? '_Sent as a direct message, open it in Zammad to read it._' : question),
      SlackBot::Blocks.context("#{by} #{links.join(' · ')}"),
    ]
  end

  def question
    SlackBot::Mrkdwn.from_html(ticket.articles.first.body)
  end
end
