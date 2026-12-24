# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe Attend::Client do
  subject(:client) { described_class.new }

  let(:api) { 'https://attend.example.com/api/v1' }

  before { Setting.set('attend_config', { endpoint: 'https://attend.example.com/', api_token: 'attend-token' }) }

  it 'searches people without putting their address into a URL', :aggregate_failures do
    request = stub_request(:post, "#{api}/support/people/search")
      .with(headers: { 'Authorization' => 'Bearer attend-token' }, body: { emails: ['maya@example.com'], slack_ids: [], registration_ids: [], reference: '12345' })
      .to_return_json(body: { people: [{ id: 'p1' }] })

    expect(client.people(emails: ['maya@example.com'], ticket: build(:ticket, number: '12345'))).to eq([{ 'id' => 'p1' }])
    expect(request).to have_been_made
  end

  it 'does not keep the token or the answer in the HTTP log' do
    stub_request(:post, "#{api}/support/people/search").to_return_json(body: { people: [] })

    expect { client.people(emails: ['maya@example.com']) }.not_to change(HttpLog, :count)
  end

  it 'finds a registration' do
    stub_request(:get, "#{api}/events/jollyland/participants/lookup").with(query: { email: 'maya@example.com' }).to_return_json(body: { participant_event_id: 'r1' })

    expect(client.registration_id('jollyland', email: 'maya@example.com')).to eq('r1')
  end

  it 'returns nothing for someone without a registration' do
    stub_request(:get, "#{api}/events/jollyland/participants/lookup").with(query: { slack_id: 'U0000MAYA1' }).to_return(status: 404)

    expect(client.registration_id('jollyland', slack_id: 'U0000MAYA1')).to be_nil
  end

  { 401 => 'did not accept the API token', 403 => 'not allowed', 429 => 'too many requests', 500 => 'answered with an error' }.each do |status, message|
    it "explains HTTP #{status}", :aggregate_failures do
      stub_request(:post, "#{api}/support/people/search").to_return(status:)

      expect { client.verify! }.to raise_error(described_class::Error, include(message)) { |error| expect(error.status).to eq(status) }
    end
  end

  it 'explains when Attend is not reachable' do
    stub_request(:post, "#{api}/support/people/search").to_timeout

    expect { client.verify! }.to raise_error(described_class::Error, 'Attend could not be reached.')
  end

  it 'does not follow a redirect with the token' do
    stub_request(:post, "#{api}/support/people/search").to_return(status: 302, headers: { 'Location' => 'https://other.example.com/' })

    expect { client.verify! }.to raise_error(described_class::Error)
  end

  it 'only takes an encrypted endpoint in production', :aggregate_failures do
    allow(Rails.env).to receive(:production?).and_return(true)

    %w[http://attend.example.com https://attend.example.com/path https://user@attend.example.com https://attend.example.com?].each do |endpoint|
      expect { described_class.new({ 'endpoint' => endpoint, 'api_token' => 'x' }) }.to raise_error(described_class::Error, include('https://'))
    end
    expect { client }.not_to raise_error
  end

  it 'escapes what goes into a link' do
    expect(client.registration_url('jolly land', '../x')).to eq('https://attend.example.com/admin/events/jolly%20land/participants/..%2Fx')
  end

  it 'refuses an endpoint that is not a plain origin' do
    expect { described_class.new({ 'endpoint' => 'attend.example.com', 'api_token' => 'x' }) }.to raise_error(described_class::Error, include('https://'))
  end
end
