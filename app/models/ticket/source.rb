# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Names the place a ticket came in through, as agents know it: a mailbox, a Slack channel, a phone call.
class Ticket::Source
  NAMES = {
    'email' => __('Outgoing email'),
    'phone' => 'Phone',
    'sms'   => 'SMS',
    'web'   => __('Web form'),
  }.freeze

  def self.of(article)
    new(article).name
  end

  def initialize(article)
    @article = article
    @ticket  = article.ticket
    @type    = article.type.name
  end

  def name
    slack || mailbox || NAMES[type] || type.capitalize
  end

  private

  attr_reader :article, :ticket, :type

  def slack
    return if type != SlackBot::ARTICLE_TYPE

    ticket.preferences.dig(:slack, :direct) ? __('Slack DM') : article.to
  end

  # A channel can have several addresses, the mail names the one it was sent to.
  def mailbox
    channel_id = ticket.preferences[:channel_id]
    return if type != 'email' || channel_id.blank?

    recipients = "#{article.to},#{article.cc}".downcase
    addresses  = EmailAddress.where(channel_id:).reorder(:id).pluck(:email)

    addresses.find { |address| recipients.include?(address.downcase) } || addresses.first || 'Email'
  end
end
