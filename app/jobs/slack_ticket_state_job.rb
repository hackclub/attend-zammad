# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class SlackTicketStateJob < SlackJob
  def perform(ticket_id, change, actor_id, announcement = nil)
    conversation = SlackBot::Conversation.for(Ticket.find_by(id: ticket_id))
    return if !conversation

    actor = actor_name(actor_id)
    sync  = SlackBot::StateSync.new(conversation)

    change == 'resolved' ? sync.resolved(actor:, announcement:) : sync.reopened(actor:)
  end

  private

  def actor_name(user_id)
    user = User.find_by(id: user_id) if user_id != 1
    return 'the Attend team' if !user

    slack_id = SlackBot::Person.slack_id_of(user)
    return "<@#{slack_id}>" if slack_id

    SlackBot::Mrkdwn.escape(user.fullname(email_fallback: false).presence || 'the Attend team')
  end
end
