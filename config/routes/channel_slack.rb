# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

Zammad::Application.routes.draw do
  api_path = Rails.configuration.api_path

  match api_path + '/channels_slack_webhook/:callback_url_uuid', to: 'channels_slack#webhook', via: :post

  scope api_path do
    resources :channels_admin_slack,
              controller: 'channels_admin/slack',
              path:       'channels/admin/slack',
              only:       %i[index create update destroy] do
      member do
        post :enable
        post :disable
      end
    end
  end
end
