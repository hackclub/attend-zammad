# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

Zammad::Application.routes.draw do
  api_path = Rails.configuration.api_path

  scope "#{api_path}/integration/attend", controller: 'integration/attend' do
    post   'verify',                    action: :verify
    get    'tickets/:ticket_id/people', action: :people
    post   'tickets/:ticket_id/people', action: :add
    delete 'tickets/:ticket_id/people', action: :remove
  end
end
