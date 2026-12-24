# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe SlackBot::StateSync, performs_jobs: true do
  include_context 'with a Slack bot'

  let(:thread)  { ask_on_slack }
  let(:message) { thread.first }
  let(:ticket)  { thread.last.reload }

  before { thread }

  def change_state(name, user: agent)
    UserInfo.with_user_id(user.id) do
      Transaction.execute { ticket.reload.update!(state: Ticket::State.lookup(name:)) }
    end
    run_jobs
  end

  context 'when an agent closes the ticket in Zammad' do
    before { change_state('closed') }

    it 'says so in the thread, with a button to reopen', :aggregate_failures do
      expect(slack.posts(help_channel).last).to include(thread_ts: message[:ts], text: include('Robin Example').and(include('resolved')))
      expect(slack.posts(help_channel).last[:blocks].to_json).to include('zammad-reopen')
    end

    it 'swaps the reaction and takes the ticket off the list of the team', :aggregate_failures do
      expect(slack.reactions).to eq([[help_channel, message[:ts], 'white_check_mark']])
      expect(slack.messages.select { |elem| elem[:channel] == tickets_list }).to be_empty
    end

    it 'does not repeat itself' do
      ticket.reload.update!(title: 'Another title')

      expect { run_jobs }.not_to(change { slack.posts(help_channel).size })
    end

    it 'puts everything back when it is reopened', :aggregate_failures do
      change_state('open')

      expect(slack.posts(help_channel).last[:text]).to include('Robin Example')
      expect(slack.reactions).to eq([[help_channel, message[:ts], 'thinking_face']])
      expect(slack.messages.count { |elem| elem[:channel] == tickets_list }).to eq(1)
    end
  end

  # The article saves its ticket again through another instance, which is the one Rails runs after_commit on.
  it 'says so when an agent answers and closes in one go', :aggregate_failures do
    UserInfo.with_user_id(agent.id) do
      Transaction.execute do
        ticket.reload.update!(state: Ticket::State.lookup(name: 'closed'))
        create(:ticket_article, ticket_id: ticket.id, sender_name: 'Agent', type_name: 'note', internal: false, body: 'Done!')
      end
    end
    run_jobs

    expect(slack.posts(help_channel).map { |post| post[:text] }).to include(include('resolved'))
    expect(slack.reactions).to eq([[help_channel, message[:ts], 'white_check_mark']])
  end

  it 'mentions an agent who is linked to Slack' do
    create(:authorization, provider: 'slack', uid: robin, user: agent)
    change_state('closed')

    expect(slack.posts(help_channel).last[:text]).to include('<@U0000ROBIN>')
  end

  it 'does not name anyone when Zammad closes a ticket by itself' do
    change_state('closed', user: User.find(1))

    expect(slack.posts(help_channel).last[:text]).to include('the Attend team')
  end

  it 'stays quiet about states that do not matter to the customer' do
    expect { change_state('open') }.not_to(change { slack.posts.size })
  end

  it 'keeps the bookkeeping out of the history of the ticket' do
    expect(ticket.history_get.pluck('attribute')).not_to include('preferences')
  end
end
