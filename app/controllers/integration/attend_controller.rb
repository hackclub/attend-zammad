# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class Integration::AttendController < ApplicationController
  prepend_before_action :authenticate_and_authorize!

  SENSITIVE_FIELDS = [:api_token].freeze

  def verify
    config = unmask_sensitive_params(params, Setting.get('attend_config'))

    Attend::Client.new(endpoint: config[:endpoint], api_token: config[:api_token]).verify!

    render json: { result: 'ok' }
  rescue Attend::Client::Error => e
    render json: { result: 'failed', message: e.message }
  end

  # The people in Attend a ticket is from or about.
  def people
    render_people(find_ticket(:agent_read_access?))
  end

  # Adds someone the ticket itself does not lead to, like a child whose parent writes from another address.
  def add
    ticket      = find_ticket(:agent_update_access?)
    identifiers = Attend::TicketPeople.parse(params[:query])
    raise Exceptions::UnprocessableContent, __('Enter an email address, a Slack ID or the link to a participant in Attend.') if !identifiers

    if Attend::Client.new.people(**identifiers, ticket:).none?
      raise Exceptions::UnprocessableContent, __('Nobody in Attend matches that.')
    end

    change_added(ticket, identifiers) { |known, values| known | values }
    render_people(ticket)
  rescue Attend::Client::Error => e
    render json: { result: 'failed', message: e.message }
  end

  def remove
    ticket      = find_ticket(:agent_update_access?)
    identifiers = %i[emails slack_ids registration_ids].index_with { Array(params[:matched_by]).map(&:to_s) }

    change_added(ticket, identifiers) { |known, values| known - values }
    render_people(ticket)
  end

  private

  def find_ticket(query)
    Ticket.find(params.expect(:ticket_id)).tap { |ticket| authorize!(ticket, query) }
  end

  def render_people(ticket)
    raise Exceptions::UnprocessableContent, __('The Attend integration is not enabled.') if !Attend::Client.enabled?

    render json: { result: 'ok', people: Attend::TicketPeople.new(ticket).list }
  rescue Attend::Client::Error => e
    render json: { result: 'failed', message: e.message }
  end

  def change_added(ticket, identifiers)
    ticket.with_lock do
      data = (ticket.preferences[:attend] || {}).to_h.symbolize_keys
      identifiers.each { |type, values| data[:"added_#{type}"] = yield(Array(data[:"added_#{type}"]), values) }
      ticket.preferences[:attend] = data
      ticket.save!
    end
  end
end
