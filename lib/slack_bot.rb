# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Support tickets over Slack: direct messages to the bot and posts in the help channel.
module SlackBot
  AREA          = 'Slack::Bot'.freeze
  ADAPTER       = 'slack'.freeze
  ARTICLE_TYPE  = 'slack message'.freeze
  AUTH_PROVIDER = 'slack'.freeze

  # A bare ID or a mention. Case-sensitive, so that names like "williams" are not IDs.
  USER_ID_PATTERN = %r{\A(?:<@)?([UW][A-Z0-9]{6,})(?:\|[^>]*)?>?\z}

  def self.message_id(channel_id, timestamp)
    "slack.#{channel_id}.#{timestamp}"
  end

  def self.find_article(channel_id, timestamp)
    message_id = message_id(channel_id, timestamp)

    Ticket::Article.find_by(message_id_md5: Digest::MD5.hexdigest(message_id), message_id:)
  end

  def self.ticket_url(ticket)
    "#{Setting.get('http_type')}://#{Setting.get('fqdn')}/#ticket/zoom/#{ticket.id}"
  end
end
