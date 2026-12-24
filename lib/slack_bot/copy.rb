# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# What the bot says. English only, like the channel it answers in.
module SlackBot::Copy
  DOCS_URL        = 'https://attend.hackclub.com/docs'.freeze
  DETAIL_GUIDANCE = "Please ensure you're providing as much detail as possible. For linking to Attend users, please send the participant's admin page path, e.g. `/admin/events/haven-jollyland/participants/ATTENDEE_ID`".freeze

  RESOLVE_BUTTON    = 'Mark as resolved'.freeze
  REOPEN_BUTTON     = 'Re-open thread'.freeze
  NEW_TICKET_BUTTON = 'Ask about something else'.freeze

  ALREADY_RESOLVED  = 'Cannot mark as resolved — this ticket is already resolved!'.freeze
  NOT_RESOLVED      = "Cannot reopen — this ticket isn't resolved!".freeze
  NOT_ALLOWED       = 'Only the Attend team or the original poster can do that.'.freeze
  REPLY_ON_RESOLVED = 'This ticket is marked as resolved, so the team may not see your message. If you still need help, re-open it.'.freeze
  NEW_TICKET        = 'Sure! The next message you send here opens a new ticket.'.freeze
  THREAD_YOUR_REPLY = 'Hi there. Please ensure you\'re threading your messages to ensure the Attend team is able to get to all of your support queries.'.freeze

  module_function

  def welcome(name, first_time:, direct:)
    name = SlackBot::Mrkdwn.escape(name)
    return direct_welcome(name) if direct

    if first_time
      return <<~TEXT.strip
        Hi #{name}. Looks like this is your first time here, welcome! A member of the Attend team should be along to help you as soon as possible.
        If your question has been answered, please hit the button below to mark it as resolved.
        #{DETAIL_GUIDANCE}
      TEXT
    end

    "Hi #{name}. Someone should be along to help you soon, once your question is resolved please hit the button below to mark it as resolved. #{DETAIL_GUIDANCE}"
  end

  def direct_welcome(name)
    <<~TEXT.strip
      Hi #{name}. A member of the Attend team should be along to help you as soon as possible, and will reply in this thread.
      Anything else you send me gets added to this ticket. Once your question has been answered, please hit the button below to mark it as resolved.
    TEXT
  end

  def resolved(actor, conversation)
    "It looks like this post has been marked as resolved by #{actor}! If you need any further help, #{ask_again(conversation)}"
  end

  def resolved_by_issue(url, name, conversation)
    "The GitHub issue for this post (<#{url}|#{name}>) has been closed, so I've marked it as resolved! If you're still having trouble, #{ask_again(conversation)}"
  end

  def reopened(actor)
    "It looks like #{actor} has reopened this post! One of the Attend team will be with you shortly."
  end

  def faq(name)
    "Hi #{SlackBot::Mrkdwn.escape(name)}! This question is covered in the Attend docs, please check them out: <#{DOCS_URL}|attend.hackclub.com/docs>"
  end

  def stale(conversation)
    "It looks like this post is a bit old! If you still need help, #{ask_again(conversation)}"
  end

  def group_announcement(group_name, moved:)
    "#{moved ? 'Ticket moved to' : 'New ticket in'} #{SlackBot::Mrkdwn.escape(group_name)}"
  end

  def ask_again(conversation)
    return "just send me another message and someone'll be happy to help you out!" if conversation.direct?

    "please make a new post in <##{conversation.channel_id}> and someone'll be happy to help you out!"
  end
end
