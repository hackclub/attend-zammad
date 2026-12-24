# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Someone used a button, select or input in a message of the bot.
class SlackBot::Interaction
  HANDLERS = {
    SlackBot::Blocks::RESOLVE       => :resolve,
    SlackBot::Blocks::REOPEN        => :reopen,
    SlackBot::Blocks::NEW_TICKET    => :finish_direct_ticket,
    SlackBot::Blocks::ATTEND_EVENT  => :choose_event,
    SlackBot::Blocks::ATTEND_PERSON => :choose_participant,
    SlackBot::Blocks::GITHUB_LINK   => :link_issue,
  }.freeze

  attr_reader :channel, :payload

  def initialize(channel, payload)
    @channel = channel
    @payload = payload.with_indifferent_access
  end

  def process
    return if payload[:type] != 'block_actions' || !action

    return respond(delete_original: true) if action[:action_id] == SlackBot::Blocks::GITHUB_DISMISS

    handler = HANDLERS[action[:action_id]]
    send(handler) if handler && conversation
  end

  private

  def resolve = resolution.resolve
  def reopen  = resolution.reopen

  def action
    @action ||= payload[:actions]&.first
  end

  def block_arguments
    action[:block_id].split('|').drop(1)
  end

  def person
    @person ||= SlackBot::Person.new(channel, payload.dig(:user, :id))
  end

  def resolution
    SlackBot::Resolution.new(conversation, person)
  end

  # The ticket has to be the one of the conversation the click came from.
  def conversation
    @conversation ||= SlackBot::Conversation.for(Ticket.find_by(id: ticket_id)).then do |found|
      found if found && found.channel == channel && found.channel_id == payload.dig(:channel, :id)
    end
  end

  def ticket_id
    return block_arguments.first if [SlackBot::Blocks::ATTEND_EVENT, SlackBot::Blocks::ATTEND_PERSON].include?(action[:action_id])

    action[:value].split('|').first
  end

  def respond(**)
    SlackBot::Api.for_channel(channel).respond(payload[:response_url], { ** })
  end

  def finish_direct_ticket
    return if !resolution.allowed?

    conversation.remember(:slack, finished: true)
    conversation.post(SlackBot::Copy::NEW_TICKET)
  end

  def choose_event
    return if !resolution.allowed?

    option = action[:selected_option]
    SlackBot::AttendPrompts.new(conversation).choose_event(
      slug:       option[:value],
      name:       option.dig(:text, :text),
      message_ts: payload.dig(:message, :ts),
    )
  end

  def choose_participant
    return if !resolution.allowed?

    prompts = SlackBot::AttendPrompts.new(conversation)
    slug    = block_arguments[1]
    error   = prompts.choose_participant(person, slug:, query: action[:value])
    return respond(delete_original: true) if !error

    respond(replace_original: true, text: error, blocks: prompts.participant_blocks(slug, error:))
  end

  def link_issue
    issue = SlackBot::GitHubIssues.issue_in(action[:value])

    respond(replace_original: true, text: SlackBot::GitHubIssues.link(conversation, person, issue))
  end
end
