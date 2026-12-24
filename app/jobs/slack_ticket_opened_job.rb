# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class SlackTicketOpenedJob < SlackJob
  rescue_from SlackBot::Conversation::ThreadGoneError do
    SlackBot::Resolution.withdraw(Ticket.find(arguments.first))
  end

  def perform(ticket_id)
    conversation = SlackBot::Conversation.for(Ticket.find_by(id: ticket_id))
    return if !conversation

    SlackBot::StateSync.new(conversation).opened
    SlackAttendPromptJob.perform_later(ticket_id) if Attend::Client.enabled?
  end
end
