# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe CommunicateSlackJob, performs_jobs: true do
  include_context 'with a Slack bot'

  let(:thread)  { ask_on_slack }
  let(:message) { thread.first }
  let(:ticket)  { thread.last.reload }

  before { thread }

  def reply(**attributes)
    article = nil

    UserInfo.with_user_id(agent.id) do
      Transaction.execute do
        article = create(:ticket_article, ticket:, type_name: 'slack message', sender_name: 'Agent', content_type: 'text/html', body: '<div>Open <b>Settings</b></div>', **attributes)
        yield article if block_given?
      end
    end

    run_jobs
    article.reload
  end

  # Zammad adds a note about the failure after it.
  def failed_reply
    ticket.articles.find_by(type: Ticket::Article::Type.lookup(name: 'slack message'), sender: Ticket::Article::Sender.lookup(name: 'Agent'))
  end

  it 'posts to the thread, with the name and photo of the agent on Slack', :aggregate_failures do
    article = reply
    post    = slack.posts(help_channel).last

    expect(post).to include(thread_ts: message[:ts], text: 'Open *Settings*', username: 'Robin Example', icon_url: 'https://avatars.example.com/U0000ROBIN.png')
    expect(article).to have_attributes(message_id: "slack.#{help_channel}.#{slack.messages.last[:ts]}", to: '#attend-org-support')
    expect(article.preferences[:delivery_status]).to eq('success')
  end

  it 'uses the name from Zammad for an agent who is not on Slack' do
    slack.users.delete(robin)
    reply

    expect(slack.posts(help_channel).last).to include(username: 'Robin Example').and not_include(:icon_url)
  end

  it 'keeps internal notes in Zammad' do
    expect { reply(internal: true) }.not_to(change { slack.posts.size })
  end

  it 'does not post articles of other types' do
    expect { reply(type_name: 'note', internal: false) }.not_to(change { slack.posts.size })
  end

  it 'uploads files after the text', :aggregate_failures do
    stub_request(:post, 'https://files.slack.com/upload/v1/guide.pdf')
    article = reply { |new_article| create(:store, object: 'Ticket::Article', o_id: new_article.id, data: 'pdf', filename: 'guide.pdf') }

    expect(slack.calls_to('files.completeUploadExternal')).to contain_exactly(include(channel_id: help_channel, thread_ts: message[:ts], files: [{ 'id' => 'F-guide.pdf', 'title' => 'guide.pdf' }]))
    expect(article.preferences[:delivery_status]).to eq('success')
  end

  it 'does not post the text again when a file fails', :aggregate_failures do
    attempts = 0
    stub_request(:post, 'https://files.slack.com/upload/v1/guide.pdf').to_return { { status: (attempts += 1) == 1 ? 500 : 200 } }

    expect { reply { |new_article| create(:store, object: 'Ticket::Article', o_id: new_article.id, data: 'pdf', filename: 'guide.pdf') } }
      .to change { slack.calls_to('chat.postMessage').size }.by(1)
    expect(attempts).to eq(2)
  end

  it 'tries again when Slack is unavailable, and tells the agent in the end', :aggregate_failures do
    slack.fail_with('chat.postMessage', 'internal_error')

    expect { reply }.to raise_error(Service::Ticket::Article::Type::TemporaryDeliveryError)
    expect(slack.calls_to('chat.postMessage').count { |params| params[:text] == 'Open *Settings*' }).to eq(4)
    expect(failed_reply.preferences).to include(delivery_status: 'fail', delivery_status_message: include('internal_error'))
  end

  it 'does not try again when it is pointless', :aggregate_failures do
    slack.fail_with('chat.postMessage', 'channel_not_found')

    expect { reply }.to raise_error(Service::Ticket::Article::Type::PermanentDeliveryError)
    expect(slack.calls_to('chat.postMessage').count { |params| params[:text] == 'Open *Settings*' }).to eq(1)
  end

  it 'does not leave a reply in the channel when the question was deleted', :aggregate_failures do
    slack.delete(message)

    expect { reply }.to raise_error(Service::Ticket::Article::Type::PermanentDeliveryError)
    expect(slack.messages.pluck(:text)).not_to include('Open *Settings*')
    expect(failed_reply.preferences).to include(delivery_status: 'fail', delivery_status_message: include('was deleted'))
  end

  it 'answers a direct message in its thread' do
    question, direct_ticket = ask_on_slack('A private question', channel: direct)
    reply(ticket: direct_ticket.reload)

    expect(slack.posts(direct).last).to include(thread_ts: question[:ts], text: 'Open *Settings*')
  end
end
