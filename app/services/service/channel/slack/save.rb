# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Creates or updates the channel of a Slack app, after asking Slack whether its settings work.
class Service::Channel::Slack::Save < Service::Base
  CHANNEL_ID_PATTERN = %r{\A[CG][A-Z0-9]{6,}\z}

  attr_reader :params, :channel

  def initialize(params:, channel: nil)
    @params  = params
    @channel = channel || ::Channel.new(area: SlackBot::AREA, active: true)
  end

  def execute
    validate_params!

    channel.group_id = params[:group_id]
    channel.options  = {
      adapter:            SlackBot::ADAPTER,
      callback_url_uuid:  channel.options[:callback_url_uuid] || SecureRandom.uuid,
      bot_token:          params[:bot_token],
      user_token:         params[:user_token].presence,
      signing_secret:     params[:signing_secret],
      help_channel_id:    params[:help_channel_id],
      help_channel_name:  help_channel_name,
      tickets_channel_id: params[:tickets_channel_id].presence,
      team_channel_id:    params[:team_channel_id].presence,
      group_channel_ids:,
      bot:,
    }
    channel.save!
    channel
  end

  private

  def validate_params!
    %i[group_id bot_token signing_secret help_channel_id].each do |name|
      next if params[name].present?

      raise Exceptions::UnprocessableContent, "The required parameter '#{name}' is missing."
    end

    raise Exceptions::UnprocessableContent, __("The required parameter 'group_id' is invalid.") if !Group.exists?(id: params[:group_id])

    channel_ids = params.values_at(:help_channel_id, :tickets_channel_id, :team_channel_id) + group_channel_ids.values
    return if channel_ids.all? { |id| id.blank? || id.match?(CHANNEL_ID_PATTERN) }

    raise Exceptions::UnprocessableContent, __('A Slack channel ID starts with a C and is shown at the bottom of the channel details.')
  end

  # Group IDs as strings, like they come from the form and as JSON keeps them.
  def group_channel_ids
    @group_channel_ids ||= begin
      given = params[:group_channel_ids].respond_to?(:to_h) ? params[:group_channel_ids].to_h : {}

      given
        .to_h { |group_id, channel_id| [group_id.to_s, channel_id.to_s.strip] }
        .select { |group_id, channel_id| channel_id.present? && Group.exists?(id: group_id) }
    end
  end

  def api
    @api ||= SlackBot::Api.new(bot_token: params[:bot_token])
  end

  def bot
    identity = api.call('auth.test')
    raise Exceptions::UnprocessableContent, __('This is not the token of a Slack bot.') if identity['bot_id'].blank?

    if ::Channel.in_area(SlackBot::AREA).where.not(id: channel.id).any? { |other| other.options.dig(:bot, :user_id) == identity['user_id'] }
      raise Exceptions::UnprocessableContent, __('There is a channel for this bot already.')
    end

    { user_id: identity['user_id'], name: identity['user'], team_id: identity['team_id'], team_name: identity['team'], team_url: identity['url'] }
  end

  def help_channel_name
    api.call('conversations.info', { channel: params[:help_channel_id] }).dig('channel', 'name')
  end
end
