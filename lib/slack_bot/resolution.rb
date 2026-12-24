# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Resolves and reopens tickets from Slack. What the thread shows of it follows from the state of the
# ticket, see SlackBot::StateSync, so that it is the same for a change made in Zammad.
class SlackBot::Resolution
  attr_reader :conversation, :person

  # The question was deleted on Slack.
  def self.withdraw(ticket)
    Transaction.execute(reset_user_id: true, context: 'slack') do
      UserInfo.with_user_id(1) do
        Ticket::Article.create!(
          ticket:,
          type:         Ticket::Article::Type.lookup(name: 'note'),
          sender:       Ticket::Article::Sender.lookup(name: 'System'),
          internal:     true,
          content_type: 'text/plain',
          body:         'The original message was deleted on Slack.',
        )

        # Someone from the team may have answered already.
        next if ticket.articles.exists?(sender: Ticket::Article::Sender.lookup(name: 'Agent'))

        ticket.slack_announcement = 'none'
        ticket.update!(state: Ticket::State.find_by(default_close: true))
      end
    end
  end

  def initialize(conversation, person)
    @conversation = conversation
    @person       = person
  end

  def resolve(announcement: nil)
    return if !allowed?
    return tell(SlackBot::Copy::ALREADY_RESOLVED) if conversation.closed?

    change_state(Ticket::State.find_by(default_close: true), announcement:)
  end

  def reopen
    return if !allowed?
    return tell(SlackBot::Copy::NOT_RESOLVED) if !conversation.closed?

    change_state(Ticket::State.find_by(default_follow_up: true))
  end

  def allowed?
    return true if person.slack_id == conversation.requester_id || person.helper?

    tell(SlackBot::Copy::NOT_ALLOWED)
    false
  end

  private

  def tell(text)
    conversation.post_privately(person.slack_id, text)
  end

  def change_state(state, announcement: nil)
    ticket = conversation.ticket

    Transaction.execute(reset_user_id: true, context: 'slack') do
      UserInfo.with_user_id(person.user.id) do
        ticket.with_lock do
          ticket.slack_announcement = announcement
          ticket.state = state
          ticket.owner = person.user if ticket.owner_id == 1 && person.agent? && person.user.group_access?(ticket.group_id, 'full')
          ticket.save!
        end
      end
    end
  end
end
