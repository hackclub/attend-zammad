# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'rails_helper'

RSpec.describe SlackBot::Mrkdwn do
  describe '.to_html' do
    def to_html(text)
      described_class.to_html(text) { |id| { 'U0000MAYA1' => 'Maya <Example>' }[id] }
    end

    it 'converts styles' do
      expect(to_html('*bold* _italic_ ~struck~')).to eq('<b>bold</b> <i>italic</i> <s>struck</s>')
    end

    it 'leaves marks inside of words and arithmetic alone' do
      expect(to_html('snake_case_name 2 * 3 * 4')).to eq('snake_case_name 2 * 3 * 4')
    end

    it 'keeps line breaks' do
      expect(to_html("one\ntwo")).to eq('one<br>two')
    end

    it 'links URLs and email addresses' do
      expect(to_html('<https://example.com/a?b=1&amp;c=2|here> <mailto:maya@example.com|maya@example.com>'))
        .to eq('<a href="https://example.com/a?b=1&amp;c=2">here</a> <a href="mailto:maya@example.com">maya@example.com</a>')
    end

    it 'does not style the inside of links and code' do
      expect(to_html("<https://example.com/a_b_c> `*x*`\n```\n_y_\n```"))
        .to eq('<a href="https://example.com/a_b_c">https://example.com/a_b_c</a> <code>*x*</code><br><pre>_y_</pre>')
    end

    it 'names mentioned people and channels' do
      expect(to_html('<@U0000MAYA1> <@U0000OTHER> <#C0000HELP1|help> <!channel>')).to eq('@Maya &lt;Example&gt; @U0000OTHER #help @channel')
    end

    it 'does not turn other schemes into links' do
      expect(to_html('<javascript:alert(1)|click>')).to eq('&lt;javascript:alert(1)|click&gt;')
    end

    it 'converts quotes' do
      expect(to_html("&gt; one\n&gt; two\nthree")).to eq('<blockquote>one<br>two</blockquote>three')
    end
  end

  describe '.to_text' do
    it 'leaves out the markup and the addresses of links' do
      text = "Hi! *How do I* resend a waiver for <mailto:maya@example.com|maya@example.com>?\n&gt; see <https://example.com|the docs>\nthanks &amp; bye"

      expect(described_class.to_text(text).squish).to eq('Hi! How do I resend a waiver for maya@example.com? see the docs thanks & bye')
    end
  end

  describe '.from_html' do
    it 'converts styles, links and lists' do
      html = '<div>Hi <b>Maya</b>,</div><div><br></div><div>see <a href="https://example.com/docs">the docs</a>:</div><ul><li>one</li><li>two</li></ul>'

      expect(described_class.from_html(html)).to eq("Hi *Maya*,\n\nsee <https://example.com/docs|the docs>:\n\n• one\n• two")
    end

    it 'escapes text, so that nobody mentions a channel by accident' do
      expect(described_class.from_html('a &lt;!channel&gt; &amp; b')).to eq('a &lt;!channel&gt; &amp; b')
    end
  end
end
