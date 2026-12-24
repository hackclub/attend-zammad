# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# A message someone sent, edited or deleted in the help channel or in a direct message to the bot.
class SlackBot::MessageEvent
  IMPORTED_SUBTYPES = [nil, 'file_share', 'me_message', 'thread_broadcast'].freeze
  TITLE_LENGTH      = 60

  # A reply can be processed before the message it belongs to.
  ROOT_IMPORT_WINDOW = 5.minutes

  class RootNotImportedError < StandardError; end

  attr_reader :channel, :event

  def initialize(channel, event)
    @channel = channel
    @event   = event.with_indifferent_access
  end

  def process
    return if event[:type] != 'message' || !watched?

    case event[:subtype]
    when 'message_changed'  then changed
    when 'message_deleted'  then deleted(event[:previous_message])
    when *IMPORTED_SUBTYPES then import
    end
  end

  private

  def api
    @api ||= SlackBot::Api.for_channel(channel)
  end

  def direct?
    event[:channel_type] == 'im'
  end

  def watched?
    direct? || event[:channel] == channel.options[:help_channel_id]
  end

  def reply?
    event[:thread_ts].present? && event[:thread_ts] != event[:ts]
  end

  def person
    @person ||= SlackBot::Person.new(channel, event[:user])
  end

  def import
    return if event[:bot_id].present? || event[:user].blank? || event[:user] == channel.options.dig(:bot, :user_id)
    return if SlackBot.find_article(event[:channel], event[:ts])

    ticket = ticket_of_thread if reply?
    return import_reply(ticket) if ticket
    return import_question if !reply? || direct?

    # Threads from before Zammad took over have no ticket, those stay as they are.
    raise RootNotImportedError if Time.zone.at(event[:thread_ts].to_f) > ROOT_IMPORT_WINDOW.ago
  end

  def ticket_of_thread
    SlackBot.find_article(event[:channel], event[:thread_ts])&.ticket
  end

  # Direct messages often arrive in several parts, those belong to one ticket.
  def import_question
    content   = SlackBot::MessageContent.new(channel, event)
    created   = false
    ticket    = nil

    transaction do
      person.user.lock!

      ticket  = open_direct_ticket if direct?
      created = ticket.nil?
      ticket ||= create_ticket(content)
      create_article(ticket, content, sender: 'Customer')
      follow_up(ticket) if !created
    end

    return SlackTicketOpenedJob.perform_later(ticket.id) if created

    acknowledge
  end

  def import_reply(ticket)
    conversation = SlackBot::Conversation.for(ticket)
    helper       = person.helper?

    return if helper && SlackBot::Macro.run(conversation, person, event)

    remove_broadcast if !helper

    from_helper = helper && ticket.customer_id != person.user.id
    add_reply(ticket, from_helper:)
    return if !conversation

    offer_reopening(conversation) if !from_helper
    SlackBot::GitHubIssues.offer_link(conversation, person, event[:text]) if person.agent?
  end

  def add_reply(ticket, from_helper:)
    content = SlackBot::MessageContent.new(channel, event)

    transaction do
      ticket.lock!
      create_article(ticket, content, sender: from_helper ? 'Agent' : 'Customer')
      from_helper ? assign(ticket) : follow_up(ticket)
    end
  end

  def transaction(&)
    Transaction.execute(reset_user_id: true, context: 'slack') do
      UserInfo.with_user_id(person.user.id, &)
    end
  end

  def open_direct_ticket
    Ticket
      .where(customer_id: person.user.id)
      .where.not(state_id: Ticket::State.by_category_ids(:resolved))
      .reorder(id: :desc)
      .find do |ticket|
        data = ticket.preferences[:slack]
        data && data[:direct] && data[:channel_id] == event[:channel] && !data[:finished]
      end
  end

  def create_ticket(content)
    Ticket.create!(
      group_id:    channel.group_id,
      title:       content.title(TITLE_LENGTH) || "Slack message from #{person.profile[:name]}",
      state_id:    Ticket::State.find_by(default_create: true).id,
      priority_id: Ticket::Priority.find_by(default_create: true).id,
      customer_id: person.user.id,
      preferences: {
        channel_id:   channel.id,
        channel_area: channel.area,
        slack:        {
          channel_id: event[:channel],
          thread_ts:  event[:ts],
          user_id:    person.slack_id,
          direct:     direct?,
        },
      },
    )
  end

  def create_article(ticket, content, sender:)
    article = Ticket::Article.create!(
      ticket_id:    ticket.id,
      type_id:      Ticket::Article::Type.lookup(name: SlackBot::ARTICLE_TYPE).id,
      sender_id:    Ticket::Article::Sender.lookup(name: sender).id,
      to:           direct? ? channel.options.dig(:bot, :name) : "##{channel.options[:help_channel_name]}",
      message_id:   SlackBot.message_id(event[:channel], event[:ts]),
      internal:     false,
      content_type: 'text/html',
      body:         content.html,
      preferences:  {
        slack: { channel_id: event[:channel], ts: event[:ts], user_id: person.slack_id },
        links: [{ name: 'on Slack', url: permalink, target: '_blank' }],
      },
    )

    content.files.each { |file| attach(article, file) }
  end

  def attach(article, file)
    Store.create!(
      object:      'Ticket::Article',
      o_id:        article.id,
      data:        file[:data],
      filename:    file[:name],
      preferences: { 'Mime-Type' => file[:mime_type], 'Content-Type' => file[:mime_type] },
    )
  end

  def permalink
    url = "#{channel.options.dig(:bot, :team_url).to_s.chomp('/')}/archives/#{event[:channel]}/p#{event[:ts].delete('.')}"
    return url if !reply?

    "#{url}?thread_ts=#{event[:thread_ts]}&cid=#{event[:channel]}"
  end

  # A reply does not reopen a resolved ticket, the button does: most of them say "thank you".
  def follow_up(ticket)
    return if Ticket::State.by_category_ids(:resolved).include?(ticket.state_id)
    return if ticket.state.default_create

    ticket.update!(state: Ticket::State.find_by(default_follow_up: true))
  end

  def assign(ticket)
    return if Ticket::State.by_category_ids(:resolved).include?(ticket.state_id)

    ticket.state = Ticket::State.find_by(default_follow_up: true) if ticket.state.default_create
    ticket.owner = person.user if ticket.owner_id == 1 && person.agent? && person.user.group_access?(ticket.group_id, 'full')
    ticket.save!
  end

  def acknowledge
    api.add_reaction(event[:channel], event[:ts], 'eyes')
  rescue SlackBot::Api::Error => e
    Rails.logger.error e.message
  end

  def offer_reopening(conversation)
    return if !conversation.closed?

    conversation.post_privately(
      person.slack_id,
      SlackBot::Copy::REPLY_ON_RESOLVED,
      blocks: [
        SlackBot::Blocks.section(SlackBot::Copy::REPLY_ON_RESOLVED),
        SlackBot::Blocks.actions(SlackBot::Blocks.button(SlackBot::Copy::REOPEN_BUTTON, SlackBot::Blocks::REOPEN, conversation.ticket.id)),
      ],
    )
  end

  # Replies that were also sent to the channel, only a workspace admin's token can take them back.
  def remove_broadcast
    return if event[:subtype] != 'thread_broadcast' || direct? || api.user_token.blank?

    api.call('chat.delete', { channel: event[:channel], ts: event[:ts], as_user: true, broadcast_delete: true }, token: api.user_token)
    api.call('chat.postEphemeral', { channel: event[:channel], thread_ts: event[:thread_ts], user: event[:user], text: SlackBot::Copy::THREAD_YOUR_REPLY })
  rescue SlackBot::Api::Error => e
    Rails.logger.error e.message
  end

  # Slack also reports a change when it adds a link preview, only edits by the author carry `edited`.
  def changed
    message = event[:message] || {}
    return deleted(event[:previous_message]) if message[:subtype] == 'tombstone'
    return if message[:edited].blank? || message[:bot_id].present?

    article = SlackBot.find_article(event[:channel], message[:ts])
    return if !article || article.preferences.dig(:slack, :edited_ts) == message[:edited][:ts]

    content = SlackBot::MessageContent.new(channel, message)
    Transaction.execute(reset_user_id: true, context: 'slack') do
      UserInfo.with_user_id(article.created_by_id) do
        article.preferences[:slack][:edited_ts] = message[:edited][:ts]
        article.update!(body: content.html)
      end
    end
  end

  # The ticket stays, but nobody has to answer a question that was taken back.
  def deleted(message)
    return if message.blank? || (message[:thread_ts].present? && message[:thread_ts] != message[:ts])

    article = SlackBot.find_article(event[:channel], message[:ts])
    ticket  = article&.ticket
    return if !ticket || ticket.preferences.dig(:slack, :thread_ts) != message[:ts]

    SlackBot::Resolution.withdraw(ticket)
  end
end
