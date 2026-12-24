# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe SlackGroupAnnouncementJob, performs_jobs: true do
  include_context 'with a Slack bot'

  let(:safety)         { create(:group, name: 'Safety') }
  let(:safety_channel) { 'C0000SAFE1' }

  before do
    slack_channel.options[:group_channel_ids] = { safety.id.to_s => safety_channel }
    slack_channel.save!
  end

  def open_ticket(group:, title: 'Someone feels unwell at the venue')
    ticket = create(:ticket, group:, title:)
    create(:ticket_article, ticket:, type_name: 'email', sender_name: 'Customer', body: 'They need a quiet room, please call me back.')
    run_jobs
    ticket.reload
  end

  def move(ticket, group:, **)
    ticket.update!(group:, **)
    run_jobs
    ticket.reload
  end

  def text_of(post)
    post[:blocks].map { |block| block.dig('text', 'text') || block['elements'].pluck('text').join }.join("\n")
  end

  it 'announces a new ticket of the group with its title and a link, but not what was written', :aggregate_failures do
    ticket = open_ticket(group: safety)
    post   = slack.posts(safety_channel).sole

    expect(post[:text]).to eq('New ticket in Safety')
    expect(text_of(post)).to include("<#{SlackBot.ticket_url(ticket)}|##{ticket.number}> Someone feels unwell at the venue", 'Via ')
    expect(text_of(post)).not_to include('quiet room')
    expect(ticket.preferences[:slack_group_announcements]).to eq(safety_channel => slack.messages.last[:ts])
  end

  it 'says nothing about tickets of other groups' do
    open_ticket(group:)

    expect(slack.posts(safety_channel)).to be_empty
  end

  it 'escapes the title, so that it cannot mention the whole channel' do
    open_ticket(group: safety, title: '<!channel> help')

    expect(text_of(slack.posts(safety_channel).sole)).to include('&lt;!channel&gt; help')
  end

  it 'announces a ticket that is moved to the group once, however often it comes back' do
    ticket = open_ticket(group:)
    move(ticket, group: safety)
    move(ticket, group:)
    move(ticket, group: safety)

    expect(slack.posts(safety_channel).pluck(:text)).to eq(['Ticket moved to Safety'])
  end

  it 'says nothing about a ticket that is closed when it is moved' do
    ticket = open_ticket(group:)
    move(ticket, group: safety, state: Ticket::State.find_by(name: 'closed'))

    expect(slack.posts(safety_channel)).to be_empty
  end

  it 'says nothing when the Slack app is disabled' do
    slack_channel.update!(active: false)
    open_ticket(group: safety)

    expect(slack.posts(safety_channel)).to be_empty
  end
end
