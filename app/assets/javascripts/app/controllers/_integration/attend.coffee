class Attend extends App.ControllerIntegrationBase
  featureIntegration: 'attend_integration'
  featureName: 'Attend'
  featureConfig: 'attend_config'
  description: [
    [__('Shows who a ticket is from and about next to it: participants, guardians and organizers, with their registrations, waivers, travel and rooms.')]
    [__('Everything is requested from Attend when an agent opens the tab, and none of it is stored in %s.'), 'Zammad']
  ]
  events:
    'change .js-switch input': 'switch'

  render: =>
    super
    new Form(
      el: @$('.js-form')
    )

class Form extends App.Controller
  events:
    'submit form': 'update'

  constructor: ->
    super
    @render()

  render: =>
    @html App.view('integration/attend')(
      config: App.Setting.get('attend_config') || {}
    )

  # The settings are only saved when Attend accepts them.
  update: (e) =>
    e.preventDefault()
    config = @formParam(e.target)

    @formDisable(e)
    @ajax(
      id:    'attend_verify'
      type:  'POST'
      url:   "#{@apiPath}/integration/attend/verify"
      data:  JSON.stringify(endpoint: config.endpoint, api_token: config.api_token)
      success: (data) =>
        @formEnable(e)
        if data.result is 'failed'
          new App.ErrorModal(
            message:   data.message
            container: @el.closest('.content')
          )
          return
        App.Setting.set('attend_config', config, notify: true)

      error: (xhr, status) =>
        return if status is 'abort'

        @formEnable(e)
        @notify(
          type: 'error'
          msg:  xhr.responseJSON?.error_human || xhr.responseJSON?.error || __('Saving failed.')
        )
    )

class State
  @current: ->
    App.Setting.get('attend_integration')

App.Config.set(
  'IntegrationAttend'
  {
    name:        'Attend'
    target:      '#system/integration/attend'
    description: __('Participants, guardians and organizers of Hack Club events.')
    controller:  Attend
    state:       State
  }
  'NavBarIntegrations'
)
