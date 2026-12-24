# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Everyone in Attend a ticket is from or about. Only the identifiers come from Zammad, the people are
# looked up every time and never stored.
class Attend::TicketPeople
  MAX_IDENTIFIERS = 25
  EMAIL           = %r{[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+}i
  UUID            = %r{\h{8}-\h{4}-\h{4}-\h{4}-\h{12}}
  REGISTRATION    = %r{/participants/(#{UUID})}

  # What an agent may type to add someone.
  QUERY_REGISTRATION = %r{\A(#{UUID})\z}
  QUERY_EMAIL        = %r{\A(?:mailto:)?(#{EMAIL})\z}

  # Why someone is listed, the strongest reason first.
  REASONS = %i[customer added linked conversation mentioned].freeze

  attr_reader :ticket

  # Turns what an agent typed into identifiers: an email address, a Slack ID or a link to a registration.
  def self.parse(query)
    query = query.to_s.strip

    return { registration_ids: [$1.downcase] } if query =~ REGISTRATION || query =~ QUERY_REGISTRATION
    return { slack_ids: [$1] } if query =~ SlackBot::USER_ID_PATTERN
    return { emails: [$1.downcase] } if query =~ QUERY_EMAIL

    nil
  end

  def initialize(ticket)
    @ticket = ticket
  end

  def list
    collect

    return [] if @reasons.empty?

    Attend::Client.new.people(**identifiers, ticket:)
      .map { |person| person.merge('reason' => reason_for(person)) }
      .sort_by.with_index { |person, index| [REASONS.index(person['reason'].to_sym), index] }
  end

  private

  # The first reason to use an identifier stays.
  def collect
    @reasons = {}

    collect_customer
    collect_added
    collect_conversation
    collect_mentioned
  end

  def collect_customer
    note(:emails, ticket.customer.email, :customer)
    note(:slack_ids, SlackBot::Person.slack_id_of(ticket.customer), :customer)
  end

  # Added by an agent, or chosen by the customer on Slack.
  def collect_added
    data = ticket.preferences[:attend] || {}

    { emails: data[:added_emails], slack_ids: data[:added_slack_ids], registration_ids: data[:added_registration_ids] }.each do |type, values|
      Array(values).each { |value| note(type, value, :added) }
    end
    Array(data[:registration_ids]).each { |id| note(:registration_ids, id, :linked) }
  end

  def collect_conversation
    articles.each do |article|
      [article.from, article.reply_to, article.to, article.cc].compact.each do |addresses|
        addresses.scan(EMAIL).each { |email| note(:emails, email, :conversation) }
      end
      note(:slack_ids, article.preferences.dig(:slack, :user_id), :conversation) if article.sender.name == 'Customer'
    end
  end

  def collect_mentioned
    articles.each do |article|
      article.body.to_s.scan(REGISTRATION) { note(:registration_ids, $1, :linked) }

      text = article.content_type == 'text/html' ? article.body.html2text : article.body.to_s
      text.scan(EMAIL).each { |email| note(:emails, email, :mentioned) }
    end
  end

  def articles
    @articles ||= ticket.articles.includes(:sender).reorder(:id).to_a
  end

  def note(type, value, reason)
    value = type == :slack_ids ? value.to_s.strip.upcase : value.to_s.strip.downcase
    return if value.blank? || (type == :emails && own_addresses.include?(value))

    @reasons[[type, value]] ||= reason
  end

  # The addresses of the support desk and its agents say nothing about a ticket.
  def own_addresses
    @own_addresses ||= (EmailAddress.pluck(:email) + User.with_permissions('ticket.agent').reorder(nil).pluck(:email))
      .to_set { |email| email.to_s.downcase }
      .subtract([ticket.customer.email.to_s.downcase])
  end

  def identifiers
    %i[emails slack_ids registration_ids].index_with do |type|
      @reasons
        .select { |(elem_type, _value), _reason| elem_type == type }
        .sort_by { |_key, reason| REASONS.index(reason) }
        .map { |(_type, value), _reason| value }
        .first(MAX_IDENTIFIERS)
    end
  end

  def reason_for(person)
    matched_by = Array(person['matched_by']).map(&:downcase)

    @reasons
      .select { |(_type, value), _reason| matched_by.include?(value.downcase) }
      .values
      .min_by { |reason| REASONS.index(reason) } || :mentioned
  end
end
