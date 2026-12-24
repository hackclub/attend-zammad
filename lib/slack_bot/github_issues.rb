# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Links GitHub issues an agent posts in a thread. Such a ticket is resolved once its issue is closed.
module SlackBot::GitHubIssues
  # Slack wraps links as <url> or <url|label>, which the character classes stop at.
  URL_PATTERN = %r{https?://(?:www\.)?github\.com/([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)/issues/(\d+)}
  MAX_ISSUES  = 5

  Issue = Data.define(:owner, :repo, :number) do
    def url
      "https://github.com/#{owner}/#{repo}/issues/#{number}"
    end

    def name
      "#{owner}/#{repo}##{number}"
    end

    def link
      "<#{url}|#{name}>"
    end
  end

  module_function

  def enabled?
    Setting.get('github_integration').present?
  end

  # Names on GitHub are case-insensitive.
  def issues_in(text)
    text.to_s.scan(URL_PATTERN).map { |owner, repo, number| Issue.new(owner.downcase, repo.downcase, number.to_i) }.uniq
  end

  def issue_in(text)
    issues_in(text).first
  end

  def offer_link(conversation, person, text)
    return if !enabled? || conversation.closed?

    current = conversation.data.dig(:close_with_issue, :url)
    issues  = issues_in(text).reject { |issue| issue.url == current }.first(MAX_ISSUES)
    return if issues.none?

    conversation.post_privately(person.slack_id, 'Link this ticket to a GitHub issue?', blocks: offer_blocks(conversation.ticket, issues, issue_in(current)))
  end

  def offer_blocks(ticket, issues, current)
    intro = "Link this to a GitHub issue? I'll resolve the ticket once the issue is closed."
    intro += "\n_This ticket is already linked to #{current.link}, which linking another issue will replace._" if current

    [
      SlackBot::Blocks.section(intro),
      *issues.map do |issue|
        SlackBot::Blocks.section(
          ":link: #{issue.link}",
          accessory: SlackBot::Blocks.button('Link', SlackBot::Blocks::GITHUB_LINK, "#{ticket.id}|#{issue.url}", style: 'primary'),
        )
      end,
      SlackBot::Blocks.actions(SlackBot::Blocks.button('No thanks', SlackBot::Blocks::GITHUB_DISMISS, ticket.id)),
    ]
  end

  # Returns what to tell the person who clicked.
  def link(conversation, person, issue)
    return 'Only agents can link GitHub issues to tickets.' if !person.agent?
    return "This ticket has already been resolved, so I haven't linked #{issue.link}." if conversation.closed?

    case state_of(issue)
    when 'closed'
      "#{issue.link} is already closed, so I haven't linked it."
    when nil
      "I couldn't find #{issue.link} on GitHub. If it's in a private repo, the token in Zammad's GitHub integration has to be able to read it."
    else
      links = Array(conversation.ticket.preferences.dig(:github, :issue_links)) | [issue.url]
      conversation.remember(:github, issue_links: links)
      conversation.remember(:slack, close_with_issue: { url: issue.url, user_id: person.user.id })

      ":link: Linked #{issue.link} to this ticket. I'll resolve it once the issue is closed."
    end
  rescue => e
    Rails.logger.error "Could not check #{issue.name} on GitHub: #{e.message}"
    "I couldn't reach GitHub to check #{issue.link}, so I haven't linked it. Post the link again to retry."
  end

  def state_of(issue)
    Service::Ticket::ExternalReferences::IssueTracker::Item
      .execute(type: 'github', issue_link: issue.url)
      &.fetch(:icon_state)
  end

  # Called by the scheduler.
  def resolve_closed
    return if !enabled? || !Channel.in_area(SlackBot::AREA).active.exists?

    waiting_tickets.group_by { |ticket| ticket.preferences.dig(:slack, :close_with_issue, :url) }.each do |url, tickets|
      next if state_of(issue_in(url)) != 'closed'

      tickets.each { |ticket| resolve(ticket, url) }
    rescue => e
      Rails.logger.error "Could not resolve the tickets of #{url}: #{e.message}"
    end
  end

  def waiting_tickets
    Ticket
      .where(create_article_type: Ticket::Article::Type.lookup(name: SlackBot::ARTICLE_TYPE))
      .where.not(state_id: Ticket::State.by_category_ids(:resolved))
      .find_each
      .select { |ticket| ticket.preferences.dig(:slack, :close_with_issue, :url).present? }
  end

  def resolve(ticket, url)
    conversation = SlackBot::Conversation.for(ticket)
    return if !conversation

    user_id = ticket.preferences.dig(:slack, :close_with_issue, :user_id)

    Transaction.execute(reset_user_id: true, context: 'slack') do
      UserInfo.with_user_id(user_id) do
        # The link has done its job. Kept, it would resolve the ticket again after someone reopens it.
        conversation.remember(:slack, close_with_issue: nil)

        ticket.slack_announcement = url
        ticket.update!(state: Ticket::State.find_by(default_close: true))
      end
    end
  end
end
