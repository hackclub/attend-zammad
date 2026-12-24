# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe Setting::Validation::AttendConfig do
  let(:saved) { { endpoint: 'https://attend.example.com', api_token: 'attend-token' } }

  before { Setting.set('attend_config', saved) }

  def save(**changes)
    Setting.set('attend_config', saved.merge(changes))
  end

  it 'keeps the saved token with its endpoint', :aggregate_failures do
    expect { save(endpoint: 'https://other.example.com') }.to raise_error(ActiveRecord::RecordInvalid, include('Enter the API token'))
    expect(Setting.find_by(name: 'attend_config').state_current['value']).to include('endpoint' => 'https://attend.example.com')
  end

  it 'takes another endpoint with another token' do
    expect { save(endpoint: 'https://other.example.com', api_token: 'other-token') }.not_to raise_error
  end

  it 'takes another token' do
    expect { save(api_token: 'other-token') }.not_to raise_error
  end

  it 'does not mind a slash at the end' do
    expect { save(endpoint: 'https://attend.example.com/') }.not_to raise_error
  end

  it 'can be emptied' do
    expect { Setting.set('attend_config', {}) }.not_to raise_error
  end
end
