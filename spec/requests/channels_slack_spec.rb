# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe 'Slack webhook', performs_jobs: true, type: :request do
  let(:channel) { create(:slack_channel) }
  let(:secret)  { channel.options[:signing_secret] }
  let(:path)    { "/api/v1/channels_slack_webhook/#{channel.options[:callback_url_uuid]}" }
  let(:event)   { { type: 'event_callback', event_id: 'Ev1', event: { type: 'message', user: 'U0000MAYA1', text: 'Hi', channel: 'C0000HELP1', ts: '1.1' } } }

  def deliver(body, content_type: 'application/json', secret: self.secret, timestamp: Time.zone.now.to_i, url: path)
    signature = "v0=#{OpenSSL::HMAC.hexdigest('SHA256', secret, "v0:#{timestamp}:#{body}")}"

    post url, params: body, headers: { 'CONTENT_TYPE' => content_type, 'X-Slack-Request-Timestamp' => timestamp.to_s, 'X-Slack-Signature' => signature }
  end

  it 'answers the check of the URL' do
    deliver({ type: 'url_verification', challenge: 'abc' }.to_json)

    expect(json_response).to eq('challenge' => 'abc')
  end

  it 'takes messages', :aggregate_failures do
    expect { deliver(event.to_json) }.to have_enqueued_job(SlackEventJob).with(channel.id, 'Ev1', event[:event].deep_stringify_keys)
    expect(response).to have_http_status(:ok)
  end

  it 'takes clicks, without the parts of them nobody needs' do
    click = { type: 'block_actions', user: { id: 'U0000MAYA1' }, actions: [{ action_id: 'zammad-resolve', value: '1' }], token: 'deprecated' }

    expect { deliver("payload=#{CGI.escape(click.to_json)}", content_type: 'application/x-www-form-urlencoded') }
      .to have_enqueued_job(SlackInteractionJob).with(channel.id, click.except(:token).deep_stringify_keys)
  end

  it 'keeps what people write out of the log', :aggregate_failures do
    written = StringIO.new
    allow(ActionController::Base).to receive(:logger).and_return(ActiveSupport::Logger.new(written))

    deliver(event.deep_merge(event: { text: 'My secret question' }).to_json)
    deliver("payload=#{CGI.escape({ type: 'block_actions', message: { text: 'My secret question' } }.to_json)}", content_type: 'application/x-www-form-urlencoded')

    expect(written.string.scan('ChannelsSlackController#webhook').size).to eq(2)
    expect(written.string).not_to include('secret question')
    expect([SlackEventJob, SlackInteractionJob]).to all(have_attributes(log_arguments?: false))
  end

  it 'ignores other events' do
    expect { deliver(event.merge(event: { type: 'reaction_added' }).to_json) }.not_to have_enqueued_job(SlackEventJob)
  end

  it 'refuses a wrong signature', :aggregate_failures do
    expect { deliver(event.to_json, secret: 'wrong') }.not_to have_enqueued_job
    expect(response).to have_http_status(:forbidden)
  end

  it 'refuses a request without a signature' do
    post path, params: event, as: :json

    expect(response).to have_http_status(:forbidden)
  end

  it 'refuses an old request' do
    deliver(event.to_json, timestamp: 6.minutes.ago.to_i)

    expect(response).to have_http_status(:forbidden)
  end

  it 'refuses an unknown URL' do
    deliver(event.to_json, url: '/api/v1/channels_slack_webhook/unknown')

    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'drops events while the channel is disabled', :aggregate_failures do
    channel.update!(active: false)

    expect { deliver(event.to_json) }.not_to have_enqueued_job
    expect(response).to have_http_status(:ok)
  end
end
