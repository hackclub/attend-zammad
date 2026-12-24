# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe 'Attend integration', authenticated_as: :user, type: :request do
  let(:group)        { create(:group) }
  let(:user)         { create(:agent, email: 'agent@example.com', groups: [group]) }
  let(:customer)     { create(:customer, email: 'parent@example.com') }
  let(:ticket)       { create(:ticket, group:, customer:) }
  let(:registration) { '0b6ae0f4-5f0c-4a53-9d0e-111111111111' }
  let(:search)       { 'https://attend.example.com/api/v1/support/people/search' }
  let(:path)         { "/api/v1/integration/attend/tickets/#{ticket.id}/people" }

  # Who Attend knows, by the identifiers that lead to them.
  let(:known) { { 'parent@example.com' => 'Parent', 'kid@example.com' => 'Kid', registration => 'Kid', 'U0000MAYA1' => 'Maya' } }

  before do
    Setting.set('attend_integration', true)
    Setting.set('attend_config', { endpoint: 'https://attend.example.com', api_token: 'attend-token' })

    stub_request(:post, search).to_return do |request|
      asked  = JSON.parse(request.body).values_at('emails', 'slack_ids', 'registration_ids').flatten
      people = known.slice(*asked).group_by(&:last).map { |name, found| { type: 'participant', name:, matched_by: found.map(&:first) } }

      { body: { people: }.to_json, headers: { 'Content-Type' => 'application/json' } }
    end
  end

  def people
    json_response['people'].to_h { |person| person.values_at('name', 'reason') }
  end

  describe 'the people of a ticket' do
    it 'finds the customer' do
      get path, as: :json

      expect(people).to eq('Parent' => 'customer')
    end

    it 'finds the customer by their Slack account' do
      create(:authorization, provider: 'slack', uid: 'U0000MAYA1', user: customer)
      get path, as: :json

      expect(people).to include('Maya' => 'customer')
    end

    it 'finds people who are mentioned or copied, after the customer' do
      create(:ticket_article, ticket:, cc: 'Kid <kid@example.com>')
      get path, as: :json

      expect(people.to_a).to eq([%w[Parent customer], %w[Kid conversation]])
    end

    it 'finds an address in the text' do
      create(:ticket_article, ticket:, content_type: 'text/html', body: '<p>My child is <a href="mailto:kid@example.com">kid@example.com</a>.</p>')
      get path, as: :json

      expect(people).to include('Kid' => 'mentioned')
    end

    it 'finds a link to a registration' do
      create(:ticket_article, ticket:, body: "See https://attend.hackclub.com/admin/events/jollyland/participants/#{registration}/travel")
      get path, as: :json

      expect(people).to include('Kid' => 'linked')
    end

    it 'does not ask about the support desk and its agents' do
      create(:email_address, email: 'desk@example.com')
      create(:ticket_article, ticket:, from: 'agent@example.com', to: 'desk@example.com')
      get path, as: :json

      expect(a_request(:post, search).with { |request| JSON.parse(request.body)['emails'] == ['parent@example.com'] }).to have_been_made
    end

    it 'tells Attend which ticket it is for' do
      get path, as: :json

      expect(a_request(:post, search).with(body: hash_including('reference' => ticket.number))).to have_been_made
    end

    it 'does not keep what Attend answered' do
      get path, as: :json

      expect(ticket.reload.preferences.to_s).not_to include('Parent')
    end

    it 'explains when Attend does not answer', :aggregate_failures do
      stub_request(:post, search).to_return(status: 503)
      get path, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response).to include('result' => 'failed', 'message' => 'Attend answered with an error.')
    end

    it 'is not available when the integration is disabled' do
      Setting.set('attend_integration', false)
      get path, as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'adding someone' do
    it 'keeps the address, so that other agents see them as well', :aggregate_failures do
      post path, params: { query: ' Kid@example.com ' }, as: :json
      expect(people).to eq('Parent' => 'customer', 'Kid' => 'added')

      get path, as: :json
      expect(people).to include('Kid' => 'added')
    end

    it 'takes a link' do
      post path, params: { query: "https://attend.hackclub.com/admin/events/jollyland/participants/#{registration}" }, as: :json

      expect(people).to include('Kid' => 'added')
    end

    it 'does not keep an address nobody has', :aggregate_failures do
      post path, params: { query: 'nobody@example.com' }, as: :json

      expect(json_response['error']).to eq('Nobody in Attend matches that.')
      expect(Attend::AddedIdentifier.where(ticket:)).to be_empty
    end

    it 'explains what to enter' do
      post path, params: { query: 'Maya' }, as: :json

      expect(json_response['error']).to include('Enter an email address')
    end

    it 'keeps the same address once' do
      2.times { post path, params: { query: 'kid@example.com' }, as: :json }

      expect(Attend::AddedIdentifier.where(ticket:).pluck(:kind, :value)).to eq([%w[emails kid@example.com]])
    end

    it 'goes away with the ticket' do
      post path, params: { query: 'kid@example.com' }, as: :json

      expect { ticket.destroy! }.to change(Attend::AddedIdentifier, :count).to(0)
    end

    it 'can be undone' do
      post path, params: { query: 'kid@example.com' }, as: :json
      delete path, params: { matched_by: ['kid@example.com'] }, as: :json

      expect(people).to eq('Parent' => 'customer')
    end
  end

  describe 'who may see it' do
    context 'with an agent of another group' do
      let(:user) { create(:agent, groups: [create(:group)]) }

      it 'is forbidden', :aggregate_failures do
        get path, as: :json
        expect(response).to have_http_status(:forbidden)

        post path, params: { query: 'kid@example.com' }, as: :json
        expect(response).to have_http_status(:forbidden)
        expect(a_request(:post, search)).not_to have_been_made
      end
    end

    context 'with an agent who may only read' do
      let(:user) { create(:agent).tap { |agent| agent.group_names_access_map = { group.name => 'read' } } }

      it 'can look but not add', :aggregate_failures do
        get path, as: :json
        expect(response).to have_http_status(:ok)

        post path, params: { query: 'kid@example.com' }, as: :json
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'with the customer' do
      let(:user) { customer }

      it 'is forbidden' do
        get path, as: :json

        expect(response).to have_http_status(:forbidden)
      end

      it 'does not show whom an agent added', :aggregate_failures do
        Attend::AddedIdentifier.add(ticket, { emails: ['kid@example.com'] })

        ['', '?expand=true', '?full=true', '?all=true'].each do |view|
          get "/api/v1/tickets/#{ticket.id}#{view}", as: :json
          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include('kid@example.com')
        end
      end

      it 'can not make it look as if an agent added someone' do
        put "/api/v1/tickets/#{ticket.id}", params: { preferences: { attend: { added_emails: ['kid@example.com'] } } }, as: :json

        expect(Attend::TicketPeople.new(ticket.reload).list.pluck('name')).to eq(['Parent'])
      end
    end
  end

  describe 'checking the settings' do
    let(:user) { create(:admin) }

    it 'accepts a token that works' do
      post '/api/v1/integration/attend/verify', params: { endpoint: 'https://attend.example.com', api_token: 'attend-token' }, as: :json

      expect(json_response).to eq('result' => 'ok')
    end

    it 'uses the saved token when the browser only has its mask' do
      post '/api/v1/integration/attend/verify', params: { endpoint: 'https://attend.example.com', api_token: SensitiveParamsHelper::SENSITIVE_MASK }, as: :json

      expect(a_request(:post, search).with(headers: { 'Authorization' => 'Bearer attend-token' })).to have_been_made
    end

    it 'does not send the saved token to another endpoint', :aggregate_failures do
      other = stub_request(:any, %r{\Ahttps://other\.example\.com/})

      [SensitiveParamsHelper::SENSITIVE_MASK, '', nil].each do |api_token|
        post '/api/v1/integration/attend/verify', params: { endpoint: 'https://other.example.com', api_token: }, as: :json
        expect(json_response).to include('result' => 'failed')
      end
      expect(other).not_to have_been_made
    end

    it 'takes another endpoint with its own token' do
      other = stub_request(:post, 'https://other.example.com/api/v1/support/people/search').with(headers: { 'Authorization' => 'Bearer other-token' }).to_return_json(body: { people: [] })
      post '/api/v1/integration/attend/verify', params: { endpoint: 'https://other.example.com', api_token: 'other-token' }, as: :json

      expect(other).to have_been_made
    end

    it 'does not save another endpoint for the saved token', :aggregate_failures do
      setting = Setting.find_by(name: 'attend_config')
      put "/api/v1/settings/#{setting.id}", params: { state_current: { value: { endpoint: 'https://other.example.com', api_token: SensitiveParamsHelper::SENSITIVE_MASK } } }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(setting.reload.state_current['value']['endpoint']).to eq('https://attend.example.com')
    end

    it 'explains a token that does not' do
      stub_request(:post, search).to_return(status: 403)
      post '/api/v1/integration/attend/verify', params: { endpoint: 'https://attend.example.com', api_token: 'wrong' }, as: :json

      expect(json_response).to eq('result' => 'failed', 'message' => 'The API token is not allowed to do this in Attend.')
    end

    it 'is only for admins' do
      authenticated_as(create(:agent))
      post '/api/v1/integration/attend/verify', params: {}, as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end
end
