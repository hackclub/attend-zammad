# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe SlackBot::Interaction, performs_jobs: true do
  include_context 'with a Slack bot'

  let(:thread)  { ask_on_slack }
  let(:message) { thread.first }
  let(:ticket)  { thread.last.reload }

  before { thread }

  def state
    ticket.reload.state.name
  end

  describe 'the button to resolve' do
    let(:button) { { action_id: 'zammad-resolve', value: ticket.id.to_s } }

    it 'closes the ticket for the person who asked', :aggregate_failures do
      click_on_slack(maya, button)

      expect(state).to eq('closed')
      expect(slack.posts(help_channel).last[:text]).to include('<@U0000MAYA1>')
    end

    it 'closes it for an agent, who then owns it' do
      click_on_slack(robin, button)

      expect(ticket.reload).to have_attributes(owner: agent, state: Ticket::State.lookup(name: 'closed'))
    end

    it 'does nothing for anyone else', :aggregate_failures do
      slack.add_user('U0000SASHA', name: 'Sasha Example', email: 'sasha@example.com')
      click_on_slack('U0000SASHA', button)

      expect(state).to eq('new')
      expect(slack.calls_to('chat.postEphemeral').last).to include(user: 'U0000SASHA', text: SlackBot::Copy::NOT_ALLOWED)
    end

    it 'does nothing for a ticket of another conversation' do
      click_on_slack(maya, button, channel: direct)

      expect(state).to eq('new')
    end

    it 'says when it is resolved already' do
      2.times { click_on_slack(maya, button) }

      expect(slack.calls_to('chat.postEphemeral').last[:text]).to eq(SlackBot::Copy::ALREADY_RESOLVED)
    end
  end

  it 'reopens a ticket' do
    click_on_slack(maya, { action_id: 'zammad-resolve', value: ticket.id.to_s })
    click_on_slack(maya, { action_id: 'zammad-reopen', value: ticket.id.to_s })

    expect(state).to eq('open')
  end

  describe 'shortcuts of the team' do
    def type(user, text)
      write_on_slack(user, text, thread_ts: message[:ts])
    end

    it 'resolves with ?resolve, which does not become part of the ticket', :aggregate_failures do
      expect { type(robin, '?resolve') }.not_to change(Ticket::Article, :count)
      expect(state).to eq('closed')
    end

    it 'reopens with ?reopen' do
      type(robin, '?resolve')
      type(robin, '?reopen')

      expect(state).to eq('open')
    end

    it 'points to the docs with ?faq', :aggregate_failures do
      type(robin, '?faq')

      expect(slack.posts(help_channel).last[:text]).to include('https://attend.hackclub.com/docs')
      expect(state).to eq('closed')
    end

    it 'closes old questions with ?stale', :aggregate_failures do
      type(robin, '?stale')

      expect(slack.posts(help_channel).last[:text]).to include('this post is a bit old')
      expect(state).to eq('closed')
    end

    it 'explains an unknown one' do
      type(robin, '?reslove')

      expect(slack.calls_to('chat.postEphemeral').last[:text]).to include('is not a valid macro')
    end

    it 'is just text for everyone else', :aggregate_failures do
      expect { type(maya, '?resolve') }.to change(Ticket::Article, :count).by(1)
      expect(state).to eq('new')
    end
  end

  describe 'GitHub issues' do
    let(:url)   { 'https://github.com/example/attend/issues/12' }
    let(:issue) { { icon_state: 'open' } }

    before do
      Setting.set('github_integration', true)
      allow(Service::Ticket::ExternalReferences::IssueTracker::Item).to receive(:execute) { issue }
    end

    def link_issue
      stub_request(:post, 'https://hooks.slack.com/actions/T00000001/1/example')
      write_on_slack(robin, "Tracked in <#{url}>", thread_ts: message[:ts])
      click_on_slack(robin, { action_id: 'zammad-github-link', value: "#{ticket.id}|#{url}" })
    end

    it 'asks the agent who posted one whether to link it' do
      write_on_slack(robin, "Tracked in <#{url}>", thread_ts: message[:ts])

      expect(slack.calls_to('chat.postEphemeral').last).to include(user: robin, text: 'Link this ticket to a GitHub issue?')
    end

    it 'does not ask customers' do
      expect { write_on_slack(maya, "Is it <#{url}>?", thread_ts: message[:ts]) }.not_to(change { slack.calls_to('chat.postEphemeral').size })
    end

    it 'shows the linked issue in Zammad' do
      link_issue

      expect(ticket.reload.preferences.dig(:github, :issue_links)).to eq([url])
    end

    it 'resolves the ticket once the issue is closed', :aggregate_failures do
      link_issue
      expect { SlackBot::GitHubIssues.resolve_closed }.not_to(change { state })

      issue[:icon_state] = 'closed'
      SlackBot::GitHubIssues.resolve_closed
      run_jobs

      expect(state).to eq('closed')
      expect(slack.posts(help_channel).last[:text]).to include(url)
    end

    it 'does not resolve it again after someone reopened it' do
      link_issue
      issue[:icon_state] = 'closed'
      SlackBot::GitHubIssues.resolve_closed
      run_jobs
      click_on_slack(maya, { action_id: 'zammad-reopen', value: ticket.id.to_s })

      expect { SlackBot::GitHubIssues.resolve_closed }.not_to(change { state })
    end
  end
end
