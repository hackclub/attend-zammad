# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class AddSlackChannelAndAttendIntegration < ActiveRecord::Migration[8.1]
  def up
    # return if it's a new setup
    return if !Setting.exists?(name: 'system_init_done')

    add_channel
    add_scheduler
    add_attend_settings
    add_attend_identifiers
    add_ticket_source
  end

  private

  def add_channel
    Ticket::Article::Type.create_if_not_exists(name: 'slack message', communication: true, updated_by_id: 1, created_by_id: 1)

    Permission.create_if_not_exists(
      name:        'admin.channel_slack',
      label:       'Slack',
      description: 'Manage Slack channel of your system.',
      preferences: { prio: 1292 }
    )
  end

  def add_scheduler
    Scheduler.create_if_not_exists(
      name:          'Resolve Slack tickets whose GitHub issue was closed.',
      method:        'SlackBot::GitHubIssues.resolve_closed',
      period:        10.minutes,
      prio:          2,
      last_run:      Time.zone.now,
      active:        true,
      updated_by_id: 1,
      created_by_id: 1,
    )
  end

  def add_attend_settings
    Setting.create_if_not_exists(
      title:       'Attend integration',
      name:        'attend_integration',
      area:        'Integration::Switch',
      description: 'Defines if the Attend (https://attend.hackclub.com) integration is enabled or not.',
      options:     {
        form: [
          {
            display: '',
            null:    true,
            name:    'attend_integration',
            tag:     'boolean',
            options: {
              true  => 'yes',
              false => 'no',
            },
          },
        ],
      },
      state:       false,
      preferences: {
        prio:           1,
        authentication: true,
        permission:     ['admin.integration'],
      },
      frontend:    true
    )

    Setting.create_if_not_exists(
      title:       'Attend config',
      name:        'attend_config',
      area:        'Integration::Attend',
      description: 'Defines the Attend config.',
      options:     {},
      state:       {},
      preferences: {
        prio:        2,
        permission:  ['admin.integration'],
        validations: ['Setting::Validation::AttendConfig'],
      },
      frontend:    false,
    )
  end

  def add_attend_identifiers
    create_table :attend_added_identifiers, id: :integer do |t|
      t.references :ticket, null: false, type: :integer, index: false, foreign_key: { on_delete: :cascade }
      t.string     :kind,   null: false, limit: 50
      t.string     :value,  null: false, limit: 250
      t.timestamps precision: 3, null: false
    end
    add_index :attend_added_identifiers, %i[ticket_id kind value], unique: true
  end

  def add_ticket_source
    add_column :tickets, :source, :string, limit: 250, null: true
    add_index :tickets, [:source]
    Ticket.reset_column_information

    ObjectManager::Attribute.add(
      force:       true,
      object:      'Ticket',
      name:        'source',
      display:     'Source',
      data_type:   'input',
      data_option: {
        type:      'text',
        readonly:  1,
        null:      true,
        maxlength: 250,
        translate: true,
      },
      editable:    false,
      internal:    true,
      active:      true,
      screens:     {
        create_top: {},
        edit:       {},
      },
      to_create:   false,
      to_migrate:  false,
      to_delete:   false,
      position:    11,
    )
  end
end
