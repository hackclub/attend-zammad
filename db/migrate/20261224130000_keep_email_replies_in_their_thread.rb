# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Gmail starts a new thread when the subject of a reply differs from the original,
# so the ticket number is left out of the subject and follow-ups are found by their headers.
class KeepEmailRepliesInTheirThread < ActiveRecord::Migration[8.1]
  def up
    # return if it's a new setup
    return if !Setting.exists?(name: 'system_init_done')
    return if Setting.get('ticket_hook_position') != 'right'

    Setting.set('ticket_hook_position', 'none')
  end
end
