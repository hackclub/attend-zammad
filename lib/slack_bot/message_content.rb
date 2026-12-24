# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Text and files of a Slack message, as an article stores them.
class SlackBot::MessageContent
  attr_reader :channel, :message

  def initialize(channel, message)
    @channel = channel
    @message = message
  end

  def html
    parts = [
      to_html(message[:text]),
      *forwarded.map { |text| "<blockquote>#{to_html(text)}</blockquote>" },
      *missing_files.map { |file| missing_file_note(file) },
    ].compact_blank

    parts.join('<br>').presence || '(no text)'
  end

  def title(length)
    text = SlackBot::Mrkdwn.to_text([message[:text], *forwarded].compact_blank.join("\n")) { |id| user_name(id) }

    text.squish.truncate(length, omission: '…').presence
  end

  def files
    load_files if !@files

    @files
  end

  def missing_files
    load_files if !@missing_files

    @missing_files
  end

  private

  def to_html(text)
    SlackBot::Mrkdwn.to_html(text) { |id| user_name(id) }
  end

  def user_name(slack_id)
    SlackBot::Person.name_of(channel, slack_id)
  end

  def forwarded
    Array(message[:attachments]).filter_map do |attachment|
      attachment[:text].presence if attachment[:is_msg_unfurl] || attachment[:is_share]
    end
  end

  def load_files
    @files         = []
    @missing_files = []
    api            = SlackBot::Api.for_channel(channel)

    Array(message[:files]).each do |file|
      next if file[:mode] == 'tombstone'

      @files << {
        name:      file[:name].presence || file[:id],
        mime_type: file[:mimetype].presence || 'application/octet-stream',
        data:      api.download(file[:url_private_download].presence || file[:url_private].to_s),
      }
    rescue SlackBot::Api::Error, URI::InvalidURIError => e
      Rails.logger.error "Slack file #{file[:id]} was not imported: #{e.message}"
      @missing_files << file
    end
  end

  def missing_file_note(file)
    name = CGI.escapeHTML(file[:name].presence || file[:id].to_s)
    link = file[:permalink].to_s
    name = %(<a href="#{CGI.escapeHTML(link)}">#{name}</a>) if link.start_with?('https://')

    "<i>This file could not be copied from Slack: #{name}</i>"
  end
end
