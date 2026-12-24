# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class ChannelsAdmin::SlackController < ChannelsAdmin::BaseController
  SENSITIVE_FIELDS = %w[bot_token user_token signing_secret].freeze

  def area
    SlackBot::AREA
  end

  def create
    save_channel(params.permit!.to_h)
  end

  def update
    channel = Channel.in_area(area).find(params.expect(:id))

    save_channel(unmask_sensitive_params(params.permit!.to_h, channel.options), channel:)
  end

  private

  def save_channel(attributes, channel: nil)
    channel = Service::Channel::Slack::Save.execute(params: attributes.with_indifferent_access, channel:)

    render json: mask_sensitive_values(channel.as_json, channel)
  rescue SlackBot::Api::Error => e
    raise Exceptions::UnprocessableContent, e.message
  end

  # Masking uses dotted paths (Channel::SENSITIVE_FIELDS) for nested channel JSON responses.
  # Unmasking uses flat keys (SENSITIVE_FIELDS) for params/channel.options hashes.
  def sensitive_attributes(_input, object)
    return Channel::SENSITIVE_FIELDS if object.is_a?(Channel)

    SENSITIVE_FIELDS
  end
end
