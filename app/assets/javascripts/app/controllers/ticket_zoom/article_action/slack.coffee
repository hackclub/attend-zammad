class SlackReply
  @action: (actions, ticket, article, ui) ->
    return actions if !ticket.editable()
    return actions if ticket.currentView() is 'customer'

    if article.sender.name is 'Customer' && article.type.name is 'slack message'
      actions.push {
        name: __('reply')
        type: 'slackReply'
        icon: 'reply'
        href: '#'
      }

    actions

  @perform: (articleContainer, type, ticket, article, ui) ->
    return true if type isnt 'slackReply'

    ui.scrollToCompose()

    App.Event.trigger('ui::ticket::setArticleType', {
      ticket: ticket
      type: App.TicketArticleType.find(article.type_id)
      article: {
        to:          ''
        cc:          ''
        body:        ui.el.closest('.ticketZoom').find('.article-add [data-name="body"]').html().trim() || ''
        in_reply_to: article.message_id || ''
      }
      position: 'end'
    })

    true

  @articleTypes: (articleTypes, ticket, ui) ->
    return articleTypes if ticket.currentView() is 'customer'
    return articleTypes if !ticket || !ticket.create_article_type_id
    return articleTypes if App.TicketArticleType.find(ticket.create_article_type_id).name isnt 'slack message'

    # The formatting is kept, the server turns it into the one of Slack.
    articleTypes.push {
      name:       'slack message'
      icon:       'slack'
      attributes: []
      internal:   false
      features:   ['attachment']
    }

    articleTypes

App.Config.set('300-SlackReply', SlackReply, 'TicketZoomArticleAction')
