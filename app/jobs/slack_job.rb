# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# After the last attempt a job stays failed and shows up in the monitoring, a message must not get lost silently.
class SlackJob < ApplicationJob
  # The arguments contain what people write.
  self.log_arguments = false

  retry_on StandardError, attempts: 5, wait: ->(executions) { executions * 30.seconds }

  # The question was deleted while the bot was about to answer.
  discard_on SlackBot::Conversation::ThreadGoneError

  private

  def channel(id)
    Channel.in_area(SlackBot::AREA).active.find_by(id:)
  end
end
