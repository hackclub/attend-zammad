# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

module SlackBot::Blocks
  RESOLVE         = 'zammad-resolve'.freeze
  REOPEN          = 'zammad-reopen'.freeze
  NEW_TICKET      = 'zammad-new-ticket'.freeze
  ATTEND_EVENT    = 'zammad-attend-event'.freeze
  ATTEND_PERSON   = 'zammad-attend-participant'.freeze
  GITHUB_LINK     = 'zammad-github-link'.freeze
  GITHUB_DISMISS  = 'zammad-github-dismiss'.freeze

  # Slack's limit for the text of a section.
  MAX_SECTION_LENGTH = 3000

  module_function

  def section(text, **)
    { type: 'section', text: { type: 'mrkdwn', text: text.truncate(MAX_SECTION_LENGTH, omission: '…').presence || ' ' }, ** }
  end

  def context(text)
    { type: 'context', elements: [{ type: 'mrkdwn', text: }] }
  end

  def button(text, action_id, value, style: nil)
    { type: 'button', text: plain(text), action_id:, value: value.to_s, style: }.compact
  end

  def actions(*buttons)
    { type: 'actions', elements: buttons.compact }
  end

  def plain(text)
    { type: 'plain_text', text: }
  end
end
