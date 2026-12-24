# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe KeepEmailRepliesInTheirThread, type: :db_migration do
  it 'leaves the ticket number out of the subject' do
    Setting.set('ticket_hook_position', 'right')

    expect { migrate }.to change { Setting.get('ticket_hook_position') }.to('none')
  end

  it 'keeps a position an admin chose' do
    Setting.set('ticket_hook_position', 'left')

    expect { migrate }.not_to change { Setting.get('ticket_hook_position') }
  end
end
