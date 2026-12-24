class ChannelSlack extends App.ControllerSubContent
  @requiredPermission: 'admin.channel_slack'
  events:
    'click .js-new':     'new'
    'click .js-edit':    'edit'
    'click .js-delete':  'delete'
    'click .js-disable': 'disable'
    'click .js-enable':  'enable'
    'click .js-copy':    'copyInputToClipboard'
    'click .js-select':  'selectAll'

  constructor: ->
    super

    @title 'Slack', true
    @load()

  load: =>
    @startLoading()
    @ajax(
      id:          'slack_index'
      type:        'GET'
      url:         "#{@apiPath}/channels/admin/slack"
      processData: true
      success: (data) =>
        @stopLoading()
        App.Collection.loadAssets(data.assets)
        @html App.view('slack/index')(
          channels:   (App.Channel.find(id) for id in data.channel_ids)
          webhookUrl: @webhookUrl
        )
    )

  webhookUrl: (channel) =>
    "#{@Config.get('http_type')}://#{@Config.get('fqdn')}/#{@apiPath}/channels_slack_webhook/#{channel.options.callback_url_uuid}"

  channelOf: (e) ->
    App.Channel.find($(e.target).closest('.action').data('id'))

  new: (e) =>
    e.preventDefault()
    new SlackChannelModal(
      container:  @el.parents('.content')
      headPrefix: __('New')
      load:       @load
    )

  edit: (e) =>
    e.preventDefault()
    new SlackChannelModal(
      container:  @el.parents('.content')
      headPrefix: __('Edit')
      channel:    @channelOf(e)
      load:       @load
    )

  delete: (e) =>
    e.preventDefault()
    channel = @channelOf(e)

    new App.ControllerConfirm(
      message:     __('Are you sure?')
      buttonClass: 'btn--danger'
      container:   @el.closest('.content')
      callback:    => @change('DELETE', channel)
    )

  disable: (e) =>
    e.preventDefault()
    @change('POST', @channelOf(e), '/disable')

  enable: (e) =>
    e.preventDefault()
    @change('POST', @channelOf(e), '/enable')

  change: (type, channel, action = '') =>
    @ajax(
      id:          'slack_change'
      type:        type
      url:         "#{@apiPath}/channels/admin/slack/#{channel.id}#{action}"
      processData: true
      success:     => @load()
    )

class SlackChannelModal extends App.ControllerModal
  head: 'Slack'
  shown: true
  buttonSubmit: __('Save')
  buttonClass: 'btn--primary'
  buttonCancel: true

  content: =>
    content = $(App.view('slack/channel')(
      options: @channel?.options || {}
      groups:  _.sortBy((group for group in App.Group.all() when group.active), (group) -> group.displayName())
    ))
    content.find('.js-messagesGroup').replaceWith App.UiElement.tree_select.render(
      name:       'group_id'
      multiple:   false
      limit:      100
      null:       false
      relation:   'Group'
      nulloption: true
      value:      @channel?.group_id || 1
    )
    content

  onClosed: =>
    return if !@isChanged
    @isChanged = false
    @load()

  onSubmit: (e) =>
    element = $(e.target).closest('form').get(0)
    return false if element?.reportValidity && !element.reportValidity()

    url = "#{@apiPath}/channels/admin/slack"
    url += "/#{@channel.id}" if @channel

    @clearAlerts()
    @formDisable(e)
    @ajax(
      id:          'slack_save'
      type:        if @channel then 'PUT' else 'POST'
      url:         url
      data:        JSON.stringify(@formParams())
      processData: true
      success: =>
        @isChanged = true
        @close()
      error: (xhr) =>
        data = xhr.responseJSON || {}
        @formEnable(e)
        @showAlert(App.i18n.translatePlain(data.error_human || data.error || __('The Slack channel could not be saved.')))
    )

App.Config.set('Slack', {
  prio:       5700
  name:       'Slack'
  parent:     '#channels'
  target:     '#channels/slack'
  controller: ChannelSlack
  permission: ['admin.channel_slack']
}, 'NavBarAdmin')
