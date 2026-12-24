# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe Ticket::Article::AddsMetadataEmail do
  describe 'subject of an email reply' do
    let(:ticket)   { create(:ticket, title: 'Renamed by an agent') }
    let(:original) { create(:ticket_article, :inbound_email, ticket: ticket, subject: 'Help with my travel', message_id: '<original@example.com>') }

    it 'keeps the subject of the email it answers' do
      reply = create(:ticket_article, :outbound_email, ticket: ticket, subject: nil, in_reply_to: original.message_id)

      expect(reply.subject).to eq('Help with my travel')
    end

    it 'falls back to the ticket title without an answered email' do
      reply = create(:ticket_article, :outbound_email, ticket: ticket, subject: nil, in_reply_to: '<unknown@example.com>')

      expect(reply.subject).to eq('Renamed by an agent')
    end

    it 'keeps a subject the agent gave' do
      reply = create(:ticket_article, :outbound_email, ticket: ticket, subject: 'Something else', in_reply_to: original.message_id)

      expect(reply.subject).to eq('Something else')
    end
  end
end
