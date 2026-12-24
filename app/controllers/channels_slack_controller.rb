# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Receives the events and interactions of the Slack app. Slack wants an answer within three seconds,
# so everything but the checks happens in a job.
class ChannelsSlackController < ApplicationController
  skip_before_action :verify_csrf_token, only: :webhook

  MAX_AGE = 5.minutes

  def webhook
    channel = Channel.in_area(SlackBot::AREA).find { |elem| elem.options[:callback_url_uuid] == params[:callback_url_uuid] }
    raise Exceptions::UnprocessableContent, __('The Slack channel does not exist.') if !channel
    raise Exceptions::Forbidden, __('The Slack signature is invalid.') if !signature_valid?(channel.options[:signing_secret])

    payload = parse_payload
    return render json: { challenge: payload['challenge'] } if payload['type'] == 'url_verification'

    enqueue(channel, payload) if channel.active

    head :ok
  end

  # What people write must not end up in the log.
  def process_action(*)
    request.set_header('action_dispatch.parameter_filter', [%r{.}])
    super
  end

  private

  # https://docs.slack.dev/authentication/verifying-requests-from-slack
  def signature_valid?(secret)
    timestamp = request.headers['X-Slack-Request-Timestamp'].to_s
    signature = request.headers['X-Slack-Signature'].to_s
    return false if secret.blank? || signature.blank? || !timestamp.match?(%r{\A\d+\z})
    return false if (Time.zone.now.to_i - timestamp.to_i).abs > MAX_AGE

    expected = "v0=#{OpenSSL::HMAC.hexdigest('SHA256', secret, "v0:#{timestamp}:#{request.raw_post}")}"
    ActiveSupport::SecurityUtils.secure_compare(expected, signature)
  end

  # Events are JSON, interactions a form with JSON in it.
  def parse_payload
    json = request.media_type == 'application/x-www-form-urlencoded' ? request.request_parameters['payload'] : request.raw_post

    JSON.parse(json.to_s)
  rescue JSON::ParserError
    raise Exceptions::UnprocessableContent, __('The Slack payload is invalid.')
  end

  def enqueue(channel, payload)
    case payload['type']
    when 'event_callback'
      return if payload['event']&.dig('type') != 'message'

      SlackEventJob.perform_later(channel.id, payload['event_id'], payload['event'])
    when 'block_actions'
      SlackInteractionJob.perform_later(channel.id, payload.slice('type', 'user', 'channel', 'message', 'actions', 'response_url'))
    end
  end
end
