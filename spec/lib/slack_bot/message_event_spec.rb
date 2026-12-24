# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe SlackBot::MessageEvent, performs_jobs: true do
  include_context 'with a Slack bot'

  describe 'a post in the help channel' do
    let(:message) { ask_on_slack('How do I *add* a participant?').first }
    let(:ticket)  { SlackBot.find_article(message[:channel], message[:ts]).ticket }

    before { message }

    it 'opens a ticket for the person who wrote it', :aggregate_failures do
      expect(ticket).to have_attributes(title: 'How do I add a participant?', group:)
      expect(ticket.state.name).to eq('new')
      expect(ticket.customer).to have_attributes(firstname: 'Maya', lastname: 'Example', email: 'maya@example.com')
      expect(ticket.articles.first).to have_attributes(body: 'How do I <b>add</b> a participant?', internal: false)
      expect(ticket.articles.first.sender.name).to eq('Customer')
      expect(ticket.create_article_type.name).to eq('slack message')
    end

    it 'welcomes them in the thread, with a button to resolve', :aggregate_failures do
      welcome = slack.posts(help_channel).first

      expect(welcome).to include(thread_ts: message[:ts], text: start_with('Hi Maya Example. Looks like this is your first time here'))
      expect(welcome[:blocks].to_json).to include('zammad-resolve')
    end

    it 'marks the post and tells the team', :aggregate_failures do
      expect(slack.reactions).to eq([[help_channel, message[:ts], 'thinking_face']])
      expect(slack.posts(tickets_list).first[:blocks].to_json).to include('How do I *add* a participant?')
    end

    it 'does not import the same event twice' do
      expect { receive_slack_event(message) }.not_to change(Ticket::Article, :count)
    end

    it 'does not send an email' do
      expect(ticket.articles.reload.map { |article| article.type.name }).to eq(['slack message'])
    end
  end

  it 'ignores other channels, bots and system messages' do
    expect do
      write_on_slack(maya, 'Hello', channel: 'C0000OTHER')
      write_on_slack(maya, 'Hello', bot_id: 'B00000002')
      write_on_slack(maya, 'joined', subtype: 'channel_join')
    end.not_to change(Ticket, :count)
  end

  it 'links someone to the customer who already has their address' do
    customer = create(:customer, email: 'maya@example.com')

    expect(ask_on_slack.last.customer).to eq(customer)
  end

  it 'does not trust the address of someone from another workspace', :aggregate_failures do
    customer = create(:customer, email: 'maya@example.com')
    slack.add_user(maya, name: 'Maya Example', email: 'maya@example.com', team_id: 'T00000002')

    ticket = ask_on_slack.last

    expect(ticket.customer).not_to eq(customer)
    expect(ticket.customer.email).to be_blank
  end

  describe 'replies in a thread' do
    let(:thread) { ask_on_slack }
    let(:ticket) { thread.last }

    before { thread }

    def reply(user, text, **)
      write_on_slack(user, text, thread_ts: thread.first[:ts], **)
    end

    it 'adds one by the customer' do
      reply(maya, 'Any news?')

      expect(ticket.articles.reload.last).to have_attributes(body: 'Any news?', sender: Ticket::Article::Sender.lookup(name: 'Customer'))
    end

    it 'adds one by an agent, who then owns the ticket', :aggregate_failures do
      reply(robin, 'Let me check')

      expect(ticket.articles.reload.last).to have_attributes(sender: Ticket::Article::Sender.lookup(name: 'Agent'), created_by: agent)
      expect(ticket.reload).to have_attributes(owner: agent, state: Ticket::State.lookup(name: 'open'))
    end

    it 'does not post a reply from Slack a second time' do
      expect { reply(robin, 'Let me check') }.not_to(change { slack.posts(help_channel).size })
    end

    it 'keeps the owner when another agent replies' do
      owner = create(:agent, groups: [group])
      ticket.reload.update!(owner:)
      reply(robin, 'Let me check')

      expect(ticket.reload.owner).to eq(owner)
    end

    it 'treats someone from the team channel as part of the team, without an account of an agent', :aggregate_failures do
      slack.add_user('U0000SASHA', name: 'Sasha Example', email: 'sasha@example.com')
      slack.members[team_channel] << 'U0000SASHA'
      reply('U0000SASHA', 'I know this one')

      expect(ticket.articles.reload.last.sender.name).to eq('Agent')
      expect(ticket.reload.owner_id).to eq(1)
      expect(User.find_by(email: 'sasha@example.com').permissions?('ticket.agent')).to be(false)
    end

    it 'does not reopen a resolved ticket, but offers it', :aggregate_failures do
      ticket.reload.update!(state: Ticket::State.lookup(name: 'closed'))
      reply(maya, 'Thank you!')

      expect(ticket.reload.state.name).to eq('closed')
      expect(slack.calls_to('chat.postEphemeral').last).to include(user: maya, text: SlackBot::Copy::REPLY_ON_RESOLVED)
    end

    it 'retries a reply that arrives before its question' do
      question = slack.write(maya, 'Question', channel: help_channel)
      reply    = slack.write(maya, 'Reply', channel: help_channel, thread_ts: question[:ts])

      expect { described_class.new(slack_channel, reply).process }.to raise_error(described_class::RootNotImportedError)
    end

    it 'leaves threads from before Zammad alone' do
      expect { write_on_slack(maya, 'Reply', thread_ts: "#{2.days.ago.to_i}.000001") }.not_to change(Ticket::Article, :count)
    end
  end

  describe 'edits and deletions' do
    let(:thread)  { ask_on_slack }
    let(:message) { thread.first }
    let(:ticket)  { thread.last }

    before { thread }

    def edit(**attributes)
      receive_slack_event(type: 'message', subtype: 'message_changed', channel: help_channel, channel_type: 'channel', message: message.merge(attributes))
    end

    def remove
      slack.delete(message)
      receive_slack_event(type: 'message', subtype: 'message_deleted', channel: help_channel, channel_type: 'channel', previous_message: message)
    end

    it 'updates the article' do
      edit(text: 'How do I remove a participant?', edited: { user: maya, ts: slack.next_ts })

      expect(ticket.articles.first.reload.body).to eq('How do I remove a participant?')
    end

    it 'ignores changes nobody made, like link previews' do
      edit(text: 'Something else')

      expect(ticket.articles.first.reload.body).to eq('How do I add a participant?')
    end

    it 'closes a ticket whose question was deleted, without another word on Slack', :aggregate_failures do
      expect { remove }.not_to(change { slack.posts(help_channel).size })
      expect(ticket.reload.state.name).to eq('closed')
      expect(ticket.articles.last).to have_attributes(internal: true, body: 'The original message was deleted on Slack.')
    end

    it 'keeps it open when an agent already answered' do
      write_on_slack(robin, 'Like this', thread_ts: message[:ts])
      remove

      expect(ticket.reload.state.name).to eq('open')
    end
  end

  describe 'direct messages' do
    let(:thread)  { ask_on_slack('My event page is broken', channel: direct) }
    let(:ticket)  { thread.last }

    before { thread }

    it 'answers in a thread, with a button for another ticket' do
      expect(slack.posts(direct).first).to include(thread_ts: thread.first[:ts])
        .and include(blocks: include(include(type: 'actions', elements: include(include(action_id: 'zammad-new-ticket')))))
    end

    it 'does not show the message to the team' do
      expect(slack.posts(tickets_list).first.to_json).to include('Sent as a direct message').and not_include('My event page is broken')
    end

    it 'adds the next message to the same ticket', :aggregate_failures do
      message = write_on_slack(maya, 'It says "not found"', channel: direct)

      expect(ticket.articles.reload.size).to eq(2)
      expect(slack.reactions).to include([direct, message[:ts], 'eyes'])
    end

    it 'opens another ticket after the last one was resolved' do
      ticket.reload.update!(state: Ticket::State.lookup(name: 'closed'))

      expect { write_on_slack(maya, 'Another thing', channel: direct) }.to change(Ticket, :count).by(1)
    end

    it 'opens another ticket when they ask for it' do
      click_on_slack(maya, { action_id: 'zammad-new-ticket', value: ticket.id.to_s }, channel: direct)

      expect { write_on_slack(maya, 'Another thing', channel: direct) }.to change(Ticket, :count).by(1)
    end

    it 'finds the ticket of a reply in the thread' do
      write_on_slack(maya, 'In the thread', channel: direct, thread_ts: thread.first[:ts])

      expect(ticket.articles.reload.last.body).to eq('In the thread')
    end
  end

  describe 'files' do
    let(:file) { { id: 'F1', name: 'form.png', mimetype: 'image/png', url_private_download: 'https://files.slack.com/files-pri/form.png', permalink: 'https://example.slack.com/files/form.png' } }

    it 'attaches them' do
      stub_request(:get, 'https://files.slack.com/files-pri/form.png').to_return(body: 'png', headers: { 'Content-Type' => 'image/png' })
      ticket = ask_on_slack('See this', subtype: 'file_share', files: [file]).last

      expect(ticket.articles.first.attachments).to contain_exactly(have_attributes(filename: 'form.png', content: 'png'))
    end

    it 'links them when they can not be downloaded', :aggregate_failures do
      stub_request(:get, 'https://files.slack.com/files-pri/form.png').to_return(body: '<html>Sign in</html>', headers: { 'Content-Type' => 'text/html' })
      article = ask_on_slack('', subtype: 'file_share', files: [file]).last.articles.first

      expect(article.attachments).to be_empty
      expect(article.body).to include('This file could not be copied from Slack').and include('https://example.slack.com/files/form.png')
    end
  end

  describe 'replies that were also sent to the channel' do
    let(:slack_channel) { create(:slack_channel, group:, help_channel_id: help_channel, user_token: 'xoxp-admin') }

    it 'takes them back from the channel', :aggregate_failures do
      message = ask_on_slack.first
      reply   = write_on_slack(maya, 'Hello?', thread_ts: message[:ts], subtype: 'thread_broadcast')

      expect(slack.calls.find { |call| call.name == 'chat.delete' }).to have_attributes(token: 'xoxp-admin', params: include(ts: reply[:ts], broadcast_delete: true))
      expect(slack.calls_to('chat.postEphemeral').last).to include(user: maya, text: SlackBot::Copy::THREAD_YOUR_REPLY)
    end
  end
end
