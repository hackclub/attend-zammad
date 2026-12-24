# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class Attend::Client
  DEFAULT_ENDPOINT = 'https://attend.hackclub.com'.freeze
  TIMEOUTS         = { open_timeout: 5, read_timeout: 15, total_timeout: 20 }.freeze

  Event = Data.define(:slug, :name)

  class Error < StandardError
    attr_reader :status

    def initialize(message, status: nil)
      @status = status

      super(message)
    end
  end

  attr_reader :endpoint, :api_token

  def self.enabled?
    Setting.get('attend_integration').present? && Setting.get('attend_config')&.dig('api_token').present?
  end

  def self.endpoint_of(config)
    (config&.dig('endpoint').presence || DEFAULT_ENDPOINT).chomp('/')
  end

  # Whoever may change the settings must not get to see the saved token by sending it to a server of their own.
  def self.token_of_other_endpoint?(config, saved = Setting.get('attend_config'))
    token = saved&.dig('api_token')

    token.present? && config['api_token'] == token && endpoint_of(config) != endpoint_of(saved)
  end

  def initialize(config = Setting.get('attend_config'))
    @endpoint  = self.class.endpoint_of(config)
    @api_token = config&.dig('api_token')

    raise Error, __('The Attend endpoint has to be the start of an address with https://, without a path.') if !@endpoint.match?(endpoint_pattern)
    raise Error, __('The Attend API token is missing.') if @api_token.blank?
  end

  # Events that have not ended, run by the person with this Slack ID.
  def events_run_by(slack_id)
    data = get('/users/lookup', slack_id:)

    Array(data&.dig('events')).map { |event| Event.new(slug: event['slug'], name: event['name']) }
  end

  def registration_id(event_slug, email: nil, slack_id: nil)
    get("/events/#{ERB::Util.url_encode(event_slug)}/participants/lookup", { email:, slack_id: }.compact)&.dig('participant_event_id')
  end

  # Everyone who matches one of the identifiers, with their registrations and guardians or children.
  # `ticket` ends up in Attend's audit log.
  def people(emails: [], slack_ids: [], registration_ids: [], ticket: nil)
    post('/support/people/search', { emails:, slack_ids:, registration_ids:, reference: ticket&.number })&.dig('people') || []
  end

  # Finds nobody, but only answers a token that may use the search.
  def verify!
    people(emails: ['verify@example.com'])
    true
  end

  def event_url(slug)
    "#{endpoint}/admin/#{ERB::Util.url_encode(slug)}"
  end

  def registration_url(event_slug, registration_id)
    "#{endpoint}/admin/events/#{ERB::Util.url_encode(event_slug)}/participants/#{ERB::Util.url_encode(registration_id)}"
  end

  private

  # The token and personal data only travel encrypted, but a local Attend has no certificate.
  def endpoint_pattern
    Rails.env.production? ? %r{\Ahttps://[^/?#@]+\z}i : %r{\Ahttps?://[^/?#@]+\z}i
  end

  def get(path, params)
    handle path, UserAgent.get(url(path), params, options)
  end

  # Addresses do not belong into a URL, those end up in logs.
  def post(path, params)
    handle path, UserAgent.post(url(path), params, options)
  end

  def url(path)
    "#{endpoint}/api/v1#{path}"
  end

  # Not written to the HTTP log: it would keep the token and personal data.
  def options
    { json: true, bearer_token: api_token, do_not_follow_redirects: true, **TIMEOUTS }
  end

  def handle(path, result)
    status = result.code.to_i
    return result.data if result.success?
    return if status == 404

    message = case status
              when 0        then __('Attend could not be reached.')
              when 401      then __('Attend did not accept the API token.')
              when 403      then __('The API token is not allowed to do this in Attend.')
              when 429      then __('Attend received too many requests, try again in a few minutes.')
              else __('Attend answered with an error.')
              end
    Rails.logger.error "Attend #{path} failed with HTTP #{status}"

    raise Error.new(message, status:)
  end
end
