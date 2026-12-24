# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

require 'requests/channel_admin/base_examples'

RSpec.describe 'Slack channel admin API endpoints', authenticated_as: :user, type: :request do
  include_context 'with a Slack bot' do
    let(:slack_channel) { nil }
  end

  let(:user)   { create(:admin) }
  let(:params) { { group_id: group.id, bot_token: 'xoxb-secret', user_token: '', signing_secret: 'signing', help_channel_id: help_channel, tickets_channel_id: '', team_channel_id: team_channel } }
  let(:path)   { '/api/v1/channels/admin/slack' }

  it_behaves_like 'base channel management', factory: :slack_channel, path: :slack

  def created_channel
    Channel.in_area('Slack::Bot').last
  end

  it 'creates a channel with what Slack knows about the bot', :aggregate_failures do
    post path, params:, as: :json

    expect(response).to have_http_status(:ok)
    expect(created_channel).to have_attributes(group:, active: true)
    expect(created_channel.options).to include(adapter: 'slack', bot_token: 'xoxb-secret', help_channel_name: 'attend-org-support', tickets_channel_id: nil, callback_url_uuid: be_present)
    expect(created_channel.options[:bot]).to include(user_id: 'U0000BOT1', team_id: 'T00000001', team_url: 'https://example.slack.com/')
  end

  it 'does not send secrets to the browser', :aggregate_failures do
    post path, params:, as: :json
    expect(response.body).not_to include('xoxb-secret')

    get path, as: :json
    expect(response.body).not_to include('xoxb-secret')
  end

  it 'explains a token that does not work', :aggregate_failures do
    slack.fail_with('auth.test', 'invalid_auth')
    post path, params:, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(json_response['error']).to include('invalid_auth')
    expect(created_channel).to be_nil
  end

  it 'refuses something that is not a channel ID' do
    post path, params: params.merge(help_channel_id: '#attend-org-support'), as: :json

    expect(json_response['error']).to include('Slack channel ID')
  end

  it 'keeps a channel for each group, and forgets empty ones and groups that do not exist' do
    safety = create(:group, name: 'Safety')
    post path, params: params.merge(group_channel_ids: { safety.id.to_s => ' C0000SAFE1 ', group.id.to_s => '', '999999' => 'C0000GONE1' }), as: :json

    expect(created_channel.options[:group_channel_ids]).to eq(safety.id.to_s => 'C0000SAFE1')
  end

  it 'refuses a group channel that is not a channel ID' do
    post path, params: params.merge(group_channel_ids: { group.id.to_s => '#safety' }), as: :json

    expect(json_response['error']).to include('Slack channel ID')
  end

  it 'refuses a bot that is set up already' do
    2.times { post path, params:, as: :json }

    expect(json_response['error']).to eq('There is a channel for this bot already.')
  end

  it 'keeps the secrets and the webhook when something else changes', :aggregate_failures do
    post path, params:, as: :json
    before = created_channel.options

    put "#{path}/#{created_channel.id}", params: params.merge(json_response['options'].slice('bot_token', 'signing_secret')).merge(tickets_channel_id: tickets_list), as: :json

    expect(response).to have_http_status(:ok)
    expect(created_channel.options).to include(before.slice(:bot_token, :signing_secret, :callback_url_uuid)).and include(tickets_channel_id: tickets_list)
  end

  context 'with an agent' do
    let(:user) { create(:agent) }

    it 'is forbidden' do
      get path, as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end
end
