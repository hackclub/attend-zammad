# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Someone on Slack and their user in Zammad.
class SlackBot::Person
  TEAM_CACHE_TTL    = 10.minutes
  PROFILE_CACHE_TTL = 1.hour

  attr_reader :channel, :slack_id

  def self.slack_id_of(user)
    Authorization.find_by(provider: SlackBot::AUTH_PROVIDER, user_id: user.id)&.uid
  end

  def self.profile(channel, slack_id)
    Rails.cache.fetch("slack_bot/#{channel.id}/profile/#{slack_id}", expires_in: PROFILE_CACHE_TTL) do
      user = SlackBot::Api.for_channel(channel).user(slack_id)

      {
        name:     user.dig('profile', 'display_name').presence || user.dig('profile', 'real_name').presence || user['name'],
        email:    user.dig('profile', 'email').presence&.downcase,
        image:    user.dig('profile', 'image_512').presence || user.dig('profile', 'image_192').presence,
        trusted:  user['team_id'] == channel.options.dig(:bot, :team_id) && user['is_email_confirmed'] != false,
        is_bot:   user['is_bot'].present?,
        username: user['name'],
      }
    end
  end

  def self.name_of(channel, slack_id)
    profile(channel, slack_id)[:name]
  rescue SlackBot::Api::Error
    nil
  end

  # How an agent shows up when they reply from Zammad.
  def self.identity_of(channel, user)
    slack_id = slack_id_of(user) || slack_id_by_email(channel, user)
    profile  = slack_id && profile(channel, slack_id)
    return { username: profile[:name], icon_url: profile[:image] }.compact if profile

    { username: user.fullname(email_fallback: false).presence }.compact
  rescue SlackBot::Api::Error => e
    Rails.logger.error "Could not look up the Slack profile of user #{user.id}: #{e.message}"
    { username: user.fullname(email_fallback: false).presence }.compact
  end

  def self.slack_id_by_email(channel, user)
    return if user.email.blank?

    Rails.cache.fetch("slack_bot/#{channel.id}/slack_id/#{user.id}", expires_in: PROFILE_CACHE_TTL) do
      SlackBot::Api.for_channel(channel).user_by_email(user.email)&.dig('id')
    end
  end

  def initialize(channel, slack_id)
    @channel  = channel
    @slack_id = slack_id
  end

  def profile
    @profile ||= self.class.profile(channel, slack_id)
  end

  def user
    @user ||= linked_user || link(user_by_email || create_user)
  end

  def linked_user
    Authorization.find_by(provider: SlackBot::AUTH_PROVIDER, uid: slack_id)&.user
  end

  def agent?
    user.active? && user.permissions?('ticket.agent')
  end

  # The team channel decides who may use the shortcuts in Slack. It gives nobody access to Zammad.
  def helper?
    agent? || team_member?
  end

  private

  def team_member?
    team_channel_id = channel.options[:team_channel_id]
    return false if team_channel_id.blank?

    members = Rails.cache.fetch("slack_bot/#{channel.id}/team/#{team_channel_id}", expires_in: TEAM_CACHE_TTL) do
      SlackBot::Api.for_channel(channel).channel_members(team_channel_id)
    end

    members.include?(slack_id)
  end

  # The address decides whose tickets someone joins, an agent's included. Accounts of other workspaces
  # carry whatever address their own admins gave them.
  def user_by_email
    return if !profile[:trusted] || profile[:email].blank?

    User.find_by(email: profile[:email])
  end

  def create_user
    email = profile[:email] if profile[:trusted]

    User.create!(
      login:         email || "slack-#{slack_id.downcase}",
      firstname:     profile[:name],
      email:,
      note:          "Slack @#{profile[:username]}",
      active:        true,
      role_ids:      Role.signup_role_ids,
      updated_by_id: 1,
      created_by_id: 1,
    )
  end

  def link(user)
    Authorization.create!(provider: SlackBot::AUTH_PROVIDER, uid: slack_id, username: profile[:username], user:)

    user
  end
end
