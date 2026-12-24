# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# A Slack workspace that only exists in memory. It answers the API calls of the bot and keeps them,
# so that examples can check what ended up where.
class FakeSlack
  Call = Data.define(:name, :params, :token)

  attr_reader :calls, :messages, :reactions, :files, :users, :members, :errors

  def initialize
    @calls     = []
    @messages  = []
    @reactions = []
    @files     = {}
    @users     = {}
    @members   = Hash.new { |hash, key| hash[key] = [] }
    @errors    = {}
    @clock     = Time.zone.now.to_i
  end

  def next_ts
    @sequence = (@sequence || 0) + 1

    format('%<clock>d.%<sequence>06d', clock: @clock, sequence: @sequence)
  end

  def add_user(id, name:, email: nil, **attributes)
    users[id] = {
      id:,
      name:               name.parameterize,
      team_id:            'T00000001',
      is_email_confirmed: true,
      is_bot:             false,
      profile:            { display_name: name, real_name: name, email:, image_512: "https://avatars.example.com/#{id}.png" }.compact,
      **attributes,
    }
  end

  # A message by a person, as Slack sends it to the webhook.
  def write(user, text, channel:, thread_ts: nil, **attributes)
    message = { type: 'message', user:, text:, channel:, ts: next_ts, thread_ts:, channel_type: channel.start_with?('D') ? 'im' : 'channel', **attributes }.compact
    messages << message
    message
  end

  def delete(message)
    messages.delete_if { |elem| elem[:channel] == message[:channel] && elem[:ts] == message[:ts] }
  end

  # What the bot posted, optionally only to one channel.
  def posts(channel = nil)
    calls
      .select { |call| %w[chat.postMessage chat.postEphemeral].include?(call.name) }
      .map(&:params)
      .select { |params| channel.nil? || params[:channel] == channel }
  end

  def calls_to(method)
    calls.select { |call| call.name == method }.map(&:params)
  end

  def fail_with(method, error)
    errors[method] = error
  end

  def respond_to_request(request)
    method = request.uri.path.delete_prefix('/api/')
    params = Rack::Utils.parse_nested_query(request.body).transform_values { |value| parse(value) }.with_indifferent_access

    calls << Call.new(name: method, params:, token: request.headers['Authorization'].delete_prefix('Bearer '))
    body = errors[method] ? { ok: false, error: errors[method] } : answer(method, params)

    { status: 200, headers: { 'Content-Type' => 'application/json' }, body: { ok: true, **body }.to_json }
  end

  private

  def parse(value)
    value.start_with?('[', '{') || %w[true false].include?(value) ? JSON.parse(value) : value
  end

  def answer(method, params)
    case method
    when 'auth.test'             then { user_id: 'U0000BOT1', bot_id: 'B00000001', user: 'attend_support', team: 'Example', team_id: 'T00000001', url: 'https://example.slack.com/' }
    when 'conversations.info'    then { channel: { id: params[:channel], name: 'attend-org-support' } }
    when 'conversations.members' then { members: members[params[:channel]] }
    when 'users.info'            then found({ user: users[params[:user]] }, 'user_not_found')
    when 'users.lookupByEmail'   then found({ user: users.values.find { |user| user[:profile][:email] == params[:email] } }, 'users_not_found')
    when 'chat.postMessage'      then post(params)
    when 'chat.delete'           then delete(params).then { {} }
    when 'reactions.add'         then reactions.push(params.values_at(:channel, :timestamp, :name)).then { {} }
    when 'reactions.remove'      then reactions.delete(params.values_at(:channel, :timestamp, :name)).then { {} }
    when 'files.getUploadURLExternal' then { upload_url: "https://files.slack.com/upload/v1/#{params[:filename]}", file_id: "F-#{params[:filename]}" }
    else {}
    end
  end

  def found(answer, error)
    answer.values.first ? answer : { ok: false, error: }
  end

  # Slack drops the thread when its first message is gone, and posts to the channel instead.
  def post(params)
    thread_ts = params[:thread_ts] if messages.any? { |elem| elem[:channel] == params[:channel] && elem[:ts] == params[:thread_ts] }
    message   = { channel: params[:channel], ts: next_ts, thread_ts:, text: params[:text], bot_id: 'B00000001' }.compact
    messages << message

    { channel: params[:channel], ts: message[:ts], message: }
  end
end

RSpec.shared_context 'with a Slack bot' do
  let(:slack)         { FakeSlack.new }
  let(:help_channel)  { 'C0000HELP1' }
  let(:team_channel)  { 'C0000TEAM1' }
  let(:tickets_list)  { 'C0000LIST1' }
  let(:direct)        { 'D0000MAYA1' }
  let(:group)         { create(:group, name: 'Attend') }
  let(:slack_channel) do
    create(:slack_channel, group:, help_channel_id: help_channel, team_channel_id: team_channel, tickets_channel_id: tickets_list)
  end

  # An organizer who needs help, and an agent who is also in the workspace.
  let(:maya)  { 'U0000MAYA1' }
  let(:robin) { 'U0000ROBIN' }
  let(:agent) { create(:agent, firstname: 'Robin', lastname: 'Example', email: 'robin@example.com', groups: [group]) }

  before do
    slack_channel
    agent
    slack.add_user(maya, name: 'Maya Example', email: 'maya@example.com')
    slack.add_user(robin, name: 'Robin Example', email: 'robin@example.com')
    stub_request(:post, %r{\Ahttps://slack\.com/api/}).to_return { |request| slack.respond_to_request(request) }
  end

  # Including the jobs that are enqueued by the ones before.
  def run_jobs
    TransactionDispatcher.commit
    perform_enqueued_jobs(commit_transaction: true) while enqueued_jobs.any?
  end

  def receive_slack_event(event)
    SlackEventJob.perform_later(slack_channel.id, "Ev#{SecureRandom.hex(4)}", event.deep_stringify_keys)
    run_jobs
  end

  # Writes a message on Slack, delivers it and runs everything that follows from it.
  def write_on_slack(user, text, channel: help_channel, **)
    slack.write(user, text, channel:, **).tap { |event| receive_slack_event(event) }
  end

  def ask_on_slack(text = 'How do I add a participant?', **)
    message = write_on_slack(maya, text, **)
    [message, SlackBot.find_article(message[:channel], message[:ts]).ticket]
  end

  def click_on_slack(user, action, channel: help_channel, **payload)
    response_url = 'https://hooks.slack.com/actions/T00000001/1/example'
    action       = { value: nil, block_id: nil, **action }.compact

    SlackInteractionJob.perform_later(slack_channel.id, { type: 'block_actions', user: { id: user }, channel: { id: channel }, actions: [action], response_url:, **payload }.deep_stringify_keys)
    run_jobs
  end
end
