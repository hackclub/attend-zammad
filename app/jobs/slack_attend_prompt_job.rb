# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class SlackAttendPromptJob < SlackJob
  # The question is answered without Attend as well.
  retry_on Attend::Client::Error, attempts: 3, wait: 30.seconds do |_job, error|
    Rails.logger.error "No Attend prompt: #{error.message}"
  end

  def perform(ticket_id)
    conversation = SlackBot::Conversation.for(Ticket.find_by(id: ticket_id))
    return if !conversation || conversation.closed? || conversation.ticket.preferences[:attend].present?

    SlackBot::AttendPrompts.new(conversation).start
  end
end
