// Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

import { EnumTicketArticleSenderName } from '#shared/graphql/types.ts'

import type { TicketArticleAction, TicketArticleActionPlugin, TicketArticleType } from './types.ts'

const actionPlugin: TicketArticleActionPlugin = {
  order: 300,

  addActions(ticket, article) {
    const sender = article.sender?.name
    const type = article.type?.name

    if (sender !== EnumTicketArticleSenderName.Customer || type !== 'slack message') return []

    const action: TicketArticleAction = {
      apps: ['mobile', 'desktop'],
      label: __('Reply'),
      name: 'slack message',
      icon: 'reply',
      view: {
        agent: ['change'],
      },
      requiresForm: true,
      perform(ticket, article, { openReplyForm }) {
        openReplyForm({
          articleType: type,
          inReplyTo: article.messageId,
        })
      },
    }
    return [action]
  },

  addTypes(ticket) {
    if (ticket.createArticleType?.name !== 'slack message') return []

    // The formatting is kept, the server turns it into the one of Slack.
    const type: TicketArticleType = {
      apps: ['mobile', 'desktop'],
      value: 'slack message',
      label: 'Slack',
      buttonLabel: __('Add message'),
      icon: 'slack',
      view: {
        agent: ['change'],
      },
      internal: false,
      contentType: 'text/html',
      fields: {
        body: {
          required: true,
        },
        attachments: {},
      },
    }
    return [type]
  },
}

export default actionPlugin
