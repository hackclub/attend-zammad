// Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

import { mockPermissions } from '#tests/support/mock-permissions.ts'

import { createTestArticleTypes, createTicket } from './utils.ts'

describe('slack type', () => {
  const slackTicket = () => createTicket({ createArticleType: { name: 'slack message' } })

  it('is available to agents, with the formatting', () => {
    mockPermissions(['ticket.agent'])

    expect(createTestArticleTypes(slackTicket())).toContainEqual(
      expect.objectContaining({
        value: 'slack message',
        contentType: 'text/html',
        internal: false,
      }),
    )
  })

  it('is not available to customers', () => {
    mockPermissions(['ticket.customer'])

    expect(createTestArticleTypes(slackTicket())).not.toContainEqual(
      expect.objectContaining({ value: 'slack message' }),
    )
  })

  it('is not available for tickets from elsewhere', () => {
    mockPermissions(['ticket.agent'])

    expect(
      createTestArticleTypes(createTicket({ createArticleType: { name: 'email' } })),
    ).not.toContainEqual(expect.objectContaining({ value: 'slack message' }))
  })
})
