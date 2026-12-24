# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Asks an organizer which of their events and which participant a question is about. The answers are
# linked in the thread, and kept with the ticket for the Attend sidebar.
class SlackBot::AttendPrompts
  # Slack's limits for a select.
  MAX_OPTIONS       = 100
  MAX_OPTION_LENGTH = 75

  attr_reader :conversation

  def initialize(conversation)
    @conversation = conversation
  end

  def start
    events = client.events_run_by(conversation.requester_id)
    return if events.none?
    return ask_for_event(events) if events.many?

    conversation.post(event_text(events.first), blocks: event_blocks(events.first))
    event_chosen(events.first)
  end

  # Called with the option someone picked in the message from #ask_for_event.
  def choose_event(slug:, name:, message_ts:)
    event = Attend::Client::Event.new(slug:, name:)

    conversation.api.call('chat.update', { channel: conversation.channel_id, ts: message_ts, text: event_text(event), blocks: event_blocks(event) })
    event_chosen(event)
  end

  # Returns an error to show, or nothing when the participant was found.
  def choose_participant(person, slug:, query:)
    identifier = parse(query)
    return "That doesn't look like an email address or a Slack ID." if !identifier

    registration_id = client.registration_id(slug, **identifier)
    return 'No one is registered for this event with that email or Slack ID.' if !registration_id

    url = client.registration_url(slug, registration_id)
    conversation.post("Participant: #{url}", blocks: [
                        SlackBot::Blocks.section(":bust_in_silhouette: <@#{person.slack_id}> is asking about <#{url}|this participant>"),
                      ])
    conversation.remember(:attend, registration_ids: known_registration_ids | [registration_id])
    nil
  rescue Attend::Client::Error => e
    Rails.logger.error e.message
    "Attend couldn't look that up. Try their email instead."
  end

  def participant_blocks(slug, error: nil)
    [
      {
        type:            'input',
        block_id:        "attend-participant|#{conversation.ticket.id}|#{slug}",
        dispatch_action: true,
        label:           SlackBot::Blocks.plain('Is this about a specific participant?'),
        hint:            SlackBot::Blocks.plain('Enter their email or Slack ID and press enter to link their admin page in this thread. Only you can see this.'),
        element:         {
          type:                   'plain_text_input',
          action_id:              SlackBot::Blocks::ATTEND_PERSON,
          placeholder:            SlackBot::Blocks.plain('Their email or Slack ID'),
          dispatch_action_config: { trigger_actions_on: ['on_enter_pressed'] },
        },
      },
      (SlackBot::Blocks.context(":warning: #{error}") if error),
    ].compact
  end

  private

  def client
    @client ||= Attend::Client.new
  end

  def ask_for_event(events)
    text = "<@#{conversation.requester_id}>, which event is this question about?"

    conversation.post('Which event is this question about?', blocks: [
                        SlackBot::Blocks.section(
                          text,
                          block_id:  "attend-event|#{conversation.ticket.id}",
                          accessory: {
                            type:        'static_select',
                            action_id:   SlackBot::Blocks::ATTEND_EVENT,
                            placeholder: SlackBot::Blocks.plain('Select an event'),
                            options:     events.first(MAX_OPTIONS).map do |event|
                              { text: SlackBot::Blocks.plain(event.name.truncate(MAX_OPTION_LENGTH, omission: '…')), value: event.slug }
                            end,
                          },
                        ),
                      ])
  end

  def event_chosen(event)
    conversation.remember(:attend, event_slug: event.slug, event_name: event.name)
    conversation.post_privately(
      conversation.requester_id,
      'Is this about a specific participant? Enter their email or Slack ID.',
      blocks: participant_blocks(event.slug),
    )
  end

  def event_text(event)
    "This question is about #{SlackBot::Mrkdwn.escape(event.name)}: #{client.event_url(event.slug)}"
  end

  def event_blocks(event)
    [SlackBot::Blocks.section(":calendar: This question is about *<#{client.event_url(event.slug)}|#{SlackBot::Mrkdwn.escape(event.name)}>*")]
  end

  def parse(query)
    query = query.to_s.strip
    return { slack_id: $1 } if query =~ SlackBot::USER_ID_PATTERN
    return if query.exclude?('@') || query.match?(%r{\s})

    { email: query.downcase.delete_prefix('mailto:') }
  end

  def known_registration_ids
    Array(conversation.ticket.preferences.dig(:attend, :registration_ids))
  end
end
