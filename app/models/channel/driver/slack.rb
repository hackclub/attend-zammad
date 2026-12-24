# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class Channel::Driver::Slack
  # Returns the timestamp of the message, Slack's ID for it.
  def deliver(_options, attr, _notification = false) # rubocop:disable Style/OptionalBooleanParameter
    return if Setting.get('import_mode')

    @article      = attr[:article]
    @conversation = attr[:conversation]

    post_text
    upload_attachments

    sent[:ts]
  end

  private

  attr_reader :article, :conversation

  # What Slack already has, so that a retry does not post it twice.
  def sent
    article.preferences[:slack] ||= { channel_id: conversation.channel_id, attachment_ids: [] }
    article.preferences[:slack] # The preferences keep a copy of what is assigned.
  end

  def post_text
    return if sent[:ts]

    text = article.content_type == 'text/html' ? SlackBot::Mrkdwn.from_html(article.body) : SlackBot::Mrkdwn.escape(article.body)
    return if text.blank?

    message = conversation.post(text, **SlackBot::Person.identity_of(conversation.channel, article.created_by))
    sent[:ts] = message['ts']
    article.save!
  end

  def upload_attachments
    article.attachments.each do |attachment|
      next if sent[:attachment_ids].include?(attachment.id)

      conversation.api.upload(
        channel_id: conversation.channel_id,
        thread_ts:  conversation.thread_ts,
        filename:   attachment.filename,
        content:    attachment.content,
      )

      sent[:attachment_ids] |= [attachment.id]
      article.save!
    end
  end
end
