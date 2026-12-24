# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Shortcuts the team types into a thread, like `?resolve`.
class SlackBot::Macro
  PATTERN = %r{\A\?([a-z_]+)(?:\s|\z)}i
  ALIASES = {
    'resolve'   => :resolve,
    'close'     => :resolve,
    'reopen'    => :reopen,
    'unresolve' => :reopen,
    'open'      => :reopen,
    'faq'       => :faq,
    'stale'     => :stale,
  }.freeze

  attr_reader :conversation, :person, :event

  # Returns whether the message was a shortcut, those do not become part of the ticket.
  def self.run(conversation, person, event)
    name = event[:text].to_s[PATTERN, 1]&.downcase
    return false if !name || !conversation

    new(conversation, person, event).run(name)
    true
  end

  def initialize(conversation, person, event)
    @conversation = conversation
    @person       = person
    @event        = event
  end

  def run(name)
    macro = ALIASES[name]
    return tell("`?#{name}` is not a valid macro.") if !macro
    return tell("`?#{name}` cannot be run on a closed ticket.") if macro != :reopen && conversation.closed?

    send(macro)
    remove_message
  end

  private

  def tell(text)
    conversation.post_privately(person.slack_id, text)
  end

  def resolve
    SlackBot::Resolution.new(conversation, person).resolve
  end

  def reopen
    SlackBot::Resolution.new(conversation, person).reopen
  end

  def faq
    conversation.post(SlackBot::Copy.faq(requester_name))
    SlackBot::Resolution.new(conversation, person).resolve(announcement: 'none')
  end

  def stale
    SlackBot::Resolution.new(conversation, person).resolve(announcement: 'stale')
  end

  def requester_name
    SlackBot::Person.name_of(conversation.channel, conversation.requester_id) || conversation.ticket.customer.firstname
  end

  def remove_message
    api = conversation.api
    return if api.user_token.blank?

    api.call('chat.delete', { channel: event[:channel], ts: event[:ts] }, token: api.user_token)
  rescue SlackBot::Api::Error => e
    Rails.logger.error e.message
  end
end
