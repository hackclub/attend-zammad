# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class Controllers::Integration::AttendControllerPolicy < Controllers::ApplicationControllerPolicy
  permit! %i[people add remove], to: 'ticket.agent'
  permit! :verify, to: 'admin.integration.attend'
end
