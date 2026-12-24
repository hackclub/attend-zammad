# The participants, guardians and organizers of Attend a ticket is from or about.
#
# Attend keeps a record of whose details were shown to whom. So they are only requested when an agent
# has the ticket and this tab in front of them, not for tickets which are open in the background.
class SidebarAttend extends App.Controller
  REASONS:
    customer:     __('Customer')
    added:        __('Added')
    linked:       __('Linked')
    conversation: __('In the conversation')
    mentioned:    __('Mentioned')

  TYPES:
    participant: __('Participant')
    guardian:    __('Guardian')
    organizer:   __('Organizer')

  REQUIREMENTS:
    profile:            __('Personal details')
    travel:             __('Travel')
    accommodation:      __('Accommodation')
    health:             __('Health form')
    code_of_conduct:    __('Code of conduct')
    guardian_details:   __('Guardian details')
    guardian_portal:    __('Guardian portal')
    emergency_contacts: __('Emergency contacts')
    waiver:             __('Waiver')
    freedom_waiver:     __('Freedom waiver')
    custom_documents:   __('Other documents')

  sidebarItem: =>
    return if !@Config.get('attend_integration')
    return if !@ticket || @ticket.currentView() isnt 'agent'

    @item = {
      name:            'attend'
      badgeIcon:       'attend'
      sidebarHead:     'Attend'
      sidebarCallback: @show
      sidebarActions:  [
        {
          title:    __('Refresh')
          name:     'attend-refresh'
          callback: @load
        },
      ]
    }

    if @ticket.editable()
      @item.sidebarActions.unshift(
        title:    __('Add Person')
        name:     'attend-add'
        callback: @add
      )

    @item

  show: (el) =>
    @el = el
    @render()

  shown: =>
    @loadIfNeeded()

  ticketZoomShown: =>
    @loadIfNeeded()

  reload: =>
    @loadIfNeeded()

  loadIfNeeded: =>
    return if !@Config.get('attend_integration')
    return if !@parent?.activeState || @parentSidebar?.currentTab isnt 'attend'
    return if @loadedFor is @fingerprint()

    @load()

  # New articles and another customer may lead to other people.
  fingerprint: =>
    ticket = App.Ticket.find(@ticket.id) || @ticket

    "#{ticket.customer_id}:#{(@parent?.ticket_article_ids || []).join(',')}"

  load: =>
    @loadedFor = @fingerprint()
    @loading   = true
    @render()

    @request('GET')

  request: (type, data, callbacks = {}) =>
    @ajax(
      id:          "attend-#{type}-#{@ticket.id}"
      type:        type
      url:         "#{@apiPath}/integration/attend/tickets/#{@ticket.id}/people"
      data:        (JSON.stringify(data) if data)
      processData: true
      success: (data) =>
        if data.result isnt 'ok' && callbacks.error
          callbacks.error(data.message)
          return

        @loading = false
        @error   = (data.message if data.result isnt 'ok')
        @people  = data.people if data.people
        @render()
        callbacks.success?()

      error: (xhr, status) =>
        return if status is 'abort'

        message = xhr.responseJSON?.error_human || xhr.responseJSON?.error || __('Attend could not be reached.')
        if callbacks.error
          callbacks.error(message)
          return

        @loading = false
        @error   = message
        @render()
    )

  render: =>
    return if !@el

    opened  = @opened()
    content = $(App.view('ticket_zoom/sidebar_attend')(
      loading:  @loading
      error:    @error
      people:   (@prepare(person, index, opened) for person, index in @people || [])
      editable: @ticket.editable()
    ))

    content.on('click', '.js-reload', (e) =>
      e.preventDefault()
      @load()
    )
    content.on('click', '.js-add', (e) =>
      e.preventDefault()
      @add()
    )
    content.on('click', '.js-remove', (e) =>
      e.preventDefault()
      @remove($(e.currentTarget).data('index'))
    )

    @html(content)

  # What the agent opened or closed stays that way when the tab is rendered again.
  opened: =>
    result = {}
    @el.find('details').each(->
      result[$(@).data('key')] = @open
    )
    result

  prepare: (person, index, opened) =>
    isImportant = index is 0 || person.reason in ['added', 'linked']

    registrations = for registration, position in person.registrations || []
      key = "#{person.id}/#{registration.id}"

      _.extend({}, registration,
        key:       key
        open:      opened[key] ? (isImportant && position is 0)
        dates:     @dates(registration.event)
        className: @statusClass(registration.status)
        waitingOn: @TYPES[registration.waiting_on]
        missing:   (@REQUIREMENTS[item.key] || item.key for item in registration.requirements || [] when !item.met)
        guardians: (guardian for guardian in registration.guardians || [] when guardian.id isnt person.id)
        journeys:  @journeys(registration.travel)
      )

    _.extend({}, person,
      index:         index
      typeName:      @TYPES[person.type]
      reasonName:    @REASONS[person.reason]
      facts:         _.compact([person.pronouns, person.country])
      registrations: registrations
      more:          (person.registrations_total || 0) - registrations.length
      events:        (_.extend({}, event, dates: @dates(event)) for event in person.events || [])
      removable:     person.reason is 'added'
    )

  statusClass: (status) ->
    switch status
      when 'complete' then 'label-success'
      when 'withdrawn', 'rejected' then 'label-subtle'
      else 'label-warning'

  journeys: (travel) =>
    return [] if !travel

    for direction in ['inbound', 'outbound'] when travel[direction]
      journey = travel[direction]

      _.extend({}, journey,
        name:    if direction is 'inbound' then __('Arrival') else __('Departure')
        time:    @localTime(if direction is 'inbound' then journey.arrives_at else journey.departs_at)
        details: _.compact([journey.route, journey.reference]).join(' · ')
      )

  # Times have the offset of the place they belong to. They are shown as they are on the clock there,
  # not converted to the time zone of the agent.
  localTime: (time) ->
    return if !time

    "#{App.i18n.translateDate(time.slice(0, 10))} #{time.slice(11, 16)}"

  dates: (event) ->
    days = _.uniq(day.slice(0, 10) for day in [event.starts_at, event.ends_at] when day)

    (App.i18n.translateDate(day) for day in days).join(' – ')

  add: =>
    new AttendPersonAdd(
      container: @el.closest('.content')
      callback:  (query, modal) =>
        @request('POST', { query: query },
          success: -> modal.close()
          error:   (message) -> modal.failed(message)
        )
    )

  remove: (index) =>
    @request('DELETE', { matched_by: @people[index].matched_by })

class AttendPersonAdd extends App.ControllerModal
  head: __('Add Person')
  buttonSubmit: __('Add')
  buttonCancel: true
  shown: true
  small: true

  content: ->
    App.view('ticket_zoom/sidebar_attend_add')()

  onSubmit: (e) =>
    query = @formParams().query?.trim()
    return if !query

    @clearAlerts()
    @formDisable(e)
    @submitEvent = e
    @callback(query, @)

  failed: (message) =>
    @formEnable(@submitEvent)
    @showAlert(App.i18n.translatePlain(message))

App.Config.set('250-Attend', SidebarAttend, 'TicketZoomSidebar')
