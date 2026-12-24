# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe AddSlackChannelAndAttendIntegration, db_strategy: :reset, type: :db_migration do
  let(:attribute) { ObjectManager::Attribute.for_object('Ticket').find_by(name: 'source') }

  before do
    Ticket::Article::Type.find_by(name: 'slack message').destroy
    Permission.find_by(name: 'admin.channel_slack').destroy
    Scheduler.find_by(method: 'SlackBot::GitHubIssues.resolve_closed').destroy
    Setting.where(name: %w[attend_integration attend_config]).destroy_all
    attribute.destroy
    ActiveRecord::Migration.remove_column :tickets, :source
    Ticket.reset_column_information
  end

  it 'adds what new installations get from the seeds', :aggregate_failures do
    migrate

    expect(Ticket::Article::Type.find_by(name: 'slack message')).to be_communication
    expect(Permission).to exist(name: 'admin.channel_slack')
    expect(Scheduler).to exist(method: 'SlackBot::GitHubIssues.resolve_closed', active: true)
    expect(Setting.get('attend_integration')).to be(false)
    expect(Setting.get('attend_config')).to eq({})
    expect(Ticket.column_names).to include('source')
    expect(ObjectManager::Attribute.for_object('Ticket').find_by(name: 'source')).to have_attributes(data_type: 'input', editable: false)
  end
end
