# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe Ticket::Source do
  def source_of(type, ticket: create(:ticket), **)
    create(:ticket_article, ticket:, type_name: type, **)
    ticket.reload.source
  end

  context 'with an email' do
    let(:channel) { create(:email_channel) }
    let(:ticket)  { create(:ticket, preferences: { channel_id: channel.id }) }

    before do
      create(:email_address, channel:, email: 'first@example.com')
      create(:email_address, channel:, email: 'attend@example.com')
    end

    it 'is the address the mail was sent to' do
      expect(source_of('email', ticket:, to: 'Attend <Attend@example.com>')).to eq('attend@example.com')
    end

    it 'is the address of the mailbox when the mail does not name it' do
      expect(source_of('email', ticket:, to: 'undisclosed-recipients:;')).to eq('first@example.com')
    end

    it 'tells mails of agents apart' do
      expect(source_of('email', sender_name: 'Agent', to: 'maya@example.com')).to eq('Outgoing email')
    end
  end

  context 'with a Slack message' do
    it 'is the channel' do
      expect(source_of('slack message', to: '#help', ticket: create(:ticket, preferences: { slack: { direct: false } }))).to eq('#help')
    end

    it 'says that it was a direct message' do
      expect(source_of('slack message', to: 'Attend Support', ticket: create(:ticket, preferences: { slack: { direct: true } }))).to eq('Slack DM')
    end
  end

  it 'names other ways in' do
    expect([source_of('phone'), source_of('web'), source_of('note')]).to eq(['Phone', 'Web form', 'Note'])
  end

  it 'stays the same when somebody answers in another way' do
    ticket = create(:ticket)
    source_of('phone', ticket:)

    expect(source_of('note', ticket:)).to eq('Phone')
  end
end
