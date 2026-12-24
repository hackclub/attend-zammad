# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class SlackEventJob < SlackJob
  include HasActiveJobLock

  # Slack sends an event again when it does not get an answer in time.
  EXISTING_ACTIVE_JOB_LOCK_BEHAVIOUR = :dismiss_running

  retry_on SlackBot::MessageEvent::RootNotImportedError, attempts: 5, wait: 15.seconds do |_job, error|
    Rails.logger.error "Slack reply without a ticket: #{error.class}"
  end

  def lock_key
    "#{self.class.name}/#{arguments[0]}/#{arguments[1]}"
  end

  def perform(channel_id, _event_id, event)
    channel = channel(channel_id)
    return if !channel

    SlackBot::MessageEvent.new(channel, event).process
  end
end
