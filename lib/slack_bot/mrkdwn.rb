# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Converts between Slack's message markup and the HTML of articles.
module SlackBot::Mrkdwn
  LINK_SCHEMES = %r{\A(?:https?://|mailto:|tel:)}i
  STYLES       = { '*' => 'b', '_' => 'i', '~' => 's' }.freeze
  BLOCK_TAGS   = %w[p div section article h1 h2 h3 h4 h5 h6 ul ol table tr].freeze
  WRAPPERS     = {
    'b' => '*', 'strong' => '*', 'h1' => '*', 'h2' => '*', 'h3' => '*', 'h4' => '*', 'h5' => '*', 'h6' => '*',
    'i' => '_', 'em' => '_',
    's' => '~', 'strike' => '~', 'del' => '~'
  }.freeze

  module_function

  # Escapes text that is not ours, so that it can neither break out of a link nor mention a channel.
  def escape(text)
    text.to_s.gsub('&', '&amp;').gsub('<', '&lt;').gsub('>', '&gt;')
  end

  # Slack sends `&`, `<` and `>` escaped, unescaped ones are its own markup.
  # The block turns a user ID into a name.
  def to_html(text, &)
    kept = []
    keep = lambda do |html|
      kept << html
      "\u0000#{kept.size - 1}\u0000"
    end

    html = text.to_s.delete("\u0000")
    html = html.gsub(%r{```\n?(.+?)\n?```}m) { keep.call("<pre>#{references($1, &)}</pre>") }
    html = html.gsub(%r{`([^`\n]+)`}) { keep.call("<code>#{references($1, &)}</code>") }
    html = html.gsub(%r{<([^<>]+)>}) { keep.call(reference($1, &)) }

    STYLES.each do |mark, tag|
      mark = Regexp.escape(mark)
      html = html.gsub(%r{(?<![\p{Alnum}#{mark}])#{mark}(?=\S)([^\n#{mark}]+?)(?<=\S)#{mark}(?![\p{Alnum}#{mark}])}) { "<#{tag}>#{$1}</#{tag}>" }
    end

    html = html.gsub(%r{(?:^&gt;[^\n]*(?:\n|\z))+}) { |quote| "<blockquote>#{quote.gsub(%r{^&gt; ?}, '').chomp}</blockquote>" }
    html = html.gsub("\n", '<br>')

    html.gsub(%r{\u0000(\d+)\u0000}) { kept[$1.to_i] }
  end

  def to_text(text, &)
    Nokogiri::HTML5.fragment(to_html(text, &).gsub(%r{<br>|</?(?:blockquote|pre)>}, "\n")).text
  end

  def from_html(html)
    render_children(Nokogiri::HTML5.fragment(html.to_s))
      .gsub(%r{[ \t]+\n}, "\n")
      .gsub(%r{\n{3,}}, "\n\n")
      .strip
  end

  def references(text, &)
    text.gsub(%r{<([^<>]+)>}) { reference($1, &) }
  end

  def reference(content, &user_name)
    target, label = content.split('|', 2)

    case target
    when %r{\A@([UW][A-Z0-9]+)\z}
      "@#{CGI.escapeHTML(user_name&.call($1).presence || label.presence || $1)}"
    when %r{\A#(C[A-Z0-9]+)\z}
      "##{label.presence || $1}"
    when %r{\A!}
      label.presence || "@#{target.delete_prefix('!').split('^').first}"
    when LINK_SCHEMES
      href = target.gsub('"', '%22')
      %(<a href="#{href}">#{label.presence || target.delete_prefix('mailto:').delete_prefix('tel:')}</a>)
    else
      "&lt;#{content}&gt;"
    end
  end

  def render_children(node)
    node.children.map { |child| render(child) }.join
  end

  def render(node)
    return escape(node.text.gsub(%r{[[:space:]]+}, ' ')) if node.text?
    return '' if !node.element?

    name = node.name
    case name
    when 'br'         then "\n"
    when 'hr'         then "\n———\n"
    when 'style', 'script', 'img' then ''
    when 'pre'        then "\n```\n#{escape(node.text).strip}\n```\n"
    when 'code'       then "`#{escape(node.text)}`"
    when 'a'          then render_link(node)
    when 'li'         then render_list_item(node)
    when 'blockquote' then "\n#{render_children(node).strip.gsub(%r{^}, '> ')}\n"
    else
      content = wrap(render_children(node), WRAPPERS[name])
      BLOCK_TAGS.include?(name) ? "\n#{content.delete_prefix("\n").delete_suffix("\n")}\n" : content
    end
  end

  def render_link(node)
    label = render_children(node).strip
    href  = node['href'].to_s.strip

    # Mentions of agents point into Zammad, which the customer cannot open.
    return label if node.key?('data-mention-user-id') || !href.match?(LINK_SCHEMES)

    href = escape(href.gsub('|', '%7C'))
    return "<#{href}>" if label.blank? || label == href

    "<#{href}|#{label.tr('|', '¦')}>"
  end

  def render_list_item(node)
    list   = node.parent
    marker = if list&.name == 'ol'
               "#{list.elements.index(node) + 1}."
             else
               '•'
             end

    "\n#{marker} #{render_children(node).strip}"
  end

  # Slack only reads the marks where they touch the text.
  def wrap(content, mark)
    return content if !mark || content.strip.empty? || content.strip.include?("\n")

    content.sub(%r{\A(\s*)(.*?)(\s*)\z}m) { "#{$1}#{mark}#{$2}#{mark}#{$3}" }
  end
end
