# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class SlackBot::Api
  BASE_URL      = 'https://slack.com/api'.freeze
  FILE_HOST     = 'files.slack.com'.freeze
  RESPONSE_HOST = 'hooks.slack.com'.freeze
  MAX_FILE_SIZE = 25.megabytes

  class Error < StandardError
    # Everything else Slack answers with (channel_not_found, invalid_auth, ...) fails again on the next attempt.
    RETRYABLE = %w[ratelimited internal_error fatal_error service_unavailable request_timeout http_error].freeze

    attr_reader :code

    def initialize(code, method)
      @code = code

      super("Slack #{method} failed: #{code}")
    end

    def retryable?
      RETRYABLE.include?(code)
    end
  end

  attr_reader :bot_token, :user_token

  def initialize(bot_token:, user_token: nil)
    @bot_token  = bot_token
    @user_token = user_token
  end

  def self.for_channel(channel)
    new(bot_token: channel.options[:bot_token], user_token: channel.options[:user_token])
  end

  # The requests are not written to the HTTP log: it would keep the token and the message.
  def call(method, params = {}, token: bot_token)
    encoded = params.compact.transform_values { |value| value.is_a?(String) ? value : value.to_json }
    result  = UserAgent.post("#{BASE_URL}/#{method}", encoded, { bearer_token: token, open_timeout: 10, read_timeout: 20, total_timeout: 30 })

    raise Error.new('ratelimited', method) if result.code.to_s == '429'
    raise Error.new('http_error', method) if !result.success?

    data = JSON.parse(result.body)
    raise Error.new(data['error'] || 'unknown_error', method) if !data['ok']

    data
  rescue JSON::ParserError
    raise Error.new('http_error', method)
  end

  def post_message(**)
    call('chat.postMessage', { unfurl_links: false, unfurl_media: false, ** })
  end

  def user(user_id)
    call('users.info', { user: user_id })['user']
  end

  def user_by_email(email)
    call('users.lookupByEmail', { email: })['user']
  rescue Error => e
    raise if e.code != 'users_not_found'
  end

  def channel_members(channel_id)
    members = []
    cursor  = nil

    loop do
      page     = call('conversations.members', { channel: channel_id, limit: 200, cursor: })
      members += page['members']
      cursor   = page.dig('response_metadata', 'next_cursor').presence
      return members if !cursor
    end
  end

  def add_reaction(channel_id, timestamp, name)
    call('reactions.add', { channel: channel_id, timestamp:, name: })
  rescue Error => e
    raise if e.code != 'already_reacted'
  end

  def remove_reaction(channel_id, timestamp, name)
    call('reactions.remove', { channel: channel_id, timestamp:, name: })
  rescue Error => e
    raise if e.code != 'no_reaction'
  end

  def download(url)
    validate_host!(url, FILE_HOST)

    result = UserAgent.get(url, {}, { bearer_token: bot_token, do_not_follow_redirects: true, max_response_size: MAX_FILE_SIZE })
    raise Error.new('file_download_failed', 'file download') if !result.success?

    # Without the files:read scope Slack answers with its sign-in page instead of the file.
    raise Error.new('missing_scope', 'file download') if result.content_type.to_s.start_with?('text/html')

    result.body
  end

  def upload(channel_id:, thread_ts:, filename:, content:)
    target = call('files.getUploadURLExternal', { filename:, length: content.bytesize })
    validate_host!(target['upload_url'], FILE_HOST)

    result = UserAgent.post(target['upload_url'], {}, { send_as_raw_body: content, headers: { 'Content-Type' => 'application/octet-stream' } })
    raise Error.new('http_error', 'file upload') if !result.success?

    call('files.completeUploadExternal', { files: [{ id: target['file_id'], title: filename }], channel_id:, thread_ts: })
  end

  # Messages only one person sees can be changed through the URL that came with their click, and in no other way.
  def respond(response_url, payload)
    validate_host!(response_url, RESPONSE_HOST)

    result = UserAgent.post(response_url, payload, { json: true, jsonParseDisable: true })
    raise Error.new('http_error', 'response_url') if !result.success?
  end

  private

  def validate_host!(url, host)
    uri = URI.parse(url)
    return if uri.scheme == 'https' && uri.host == host

    raise Error.new('unexpected_host', 'request')
  end
end
