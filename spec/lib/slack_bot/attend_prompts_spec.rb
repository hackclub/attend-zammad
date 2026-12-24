# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe SlackBot::AttendPrompts, performs_jobs: true do
  include_context 'with a Slack bot'

  let(:events)       { [{ slug: 'jollyland', name: 'Jollyland' }] }
  let(:registration) { '0b6ae0f4-5f0c-4a53-9d0e-111111111111' }
  let(:attend)       { 'https://attend.example.com' }

  before do
    Setting.set('attend_integration', true)
    Setting.set('attend_config', { endpoint: attend, api_token: 'attend-token' })
    stub_request(:get, "#{attend}/api/v1/users/lookup").with(query: { slack_id: maya }).to_return_json(body: { events: })
    stub_request(:get, %r{\A#{attend}/api/v1/events/jollyland/participants/lookup}).to_return(status: 404)
    stub_request(:get, "#{attend}/api/v1/events/jollyland/participants/lookup").with(query: { email: 'kid@example.com' }).to_return_json(body: { participant_event_id: registration })
    stub_request(:post, 'https://hooks.slack.com/actions/T00000001/1/example')
  end

  def answer(ticket, query)
    click_on_slack(maya, { action_id: 'zammad-attend-participant', block_id: "attend-participant|#{ticket.id}|jollyland", value: query })
  end

  context 'when the organizer runs one event' do
    it 'links it, and asks for the participant', :aggregate_failures do
      ticket = ask_on_slack.last

      expect(slack.posts(help_channel).pluck(:text)).to include("This question is about Jollyland: #{attend}/admin/jollyland")
      expect(slack.calls_to('chat.postEphemeral').last).to include(user: maya, text: 'Is this about a specific participant? Enter their email or Slack ID.')
      expect(ticket.reload.preferences[:attend]).to include(event_slug: 'jollyland', event_name: 'Jollyland')
    end
  end

  context 'when they run several' do
    let(:events) { [{ slug: 'jollyland', name: 'Jollyland' }, { slug: 'gloomyland', name: 'Gloomyland' }] }

    it 'asks which one it is about', :aggregate_failures do
      message, ticket = ask_on_slack
      question        = slack.posts(help_channel).find { |post| post[:text] == 'Which event is this question about?' }

      expect(question).to include(thread_ts: message[:ts])
      expect(question[:blocks].to_json).to include('jollyland').and include('gloomyland')

      click_on_slack(maya, { action_id: 'zammad-attend-event', block_id: "attend-event|#{ticket.id}", selected_option: { value: 'gloomyland', text: { type: 'plain_text', text: 'Gloomyland' } } }, message: { ts: '1.1' })

      expect(slack.calls_to('chat.update').last).to include(ts: '1.1', text: "This question is about Gloomyland: #{attend}/admin/gloomyland")
      expect(ticket.reload.preferences.dig(:attend, :event_slug)).to eq('gloomyland')
    end
  end

  context 'when they run none' do
    let(:events) { [] }

    it 'does not ask' do
      ask_on_slack

      expect(slack.posts(help_channel).size).to eq(1)
    end
  end

  it 'links the participant they enter', :aggregate_failures do
    ticket = ask_on_slack.last
    answer(ticket, 'Kid@example.com')

    expect(slack.posts(help_channel).last[:text]).to eq("Participant: #{attend}/admin/events/jollyland/participants/#{registration}")
    expect(ticket.reload.preferences.dig(:attend, :registration_ids)).to eq([registration])
  end

  it 'says when nobody was found' do
    answer(ask_on_slack.last, 'nobody@example.com')

    expect(a_request(:post, 'https://hooks.slack.com/actions/T00000001/1/example').with(body: %r{No one is registered})).to have_been_made
  end

  it 'answers the question even if Attend is down', :aggregate_failures do
    stub_request(:get, "#{attend}/api/v1/users/lookup").with(query: { slack_id: maya }).to_return(status: 500)
    ask_on_slack

    expect(slack.posts(help_channel).size).to eq(1)
    expect(slack.reactions.size).to eq(1)
  end
end
