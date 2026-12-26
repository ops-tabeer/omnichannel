require 'rails_helper'

RSpec.describe Jivo::Prompts::Concerns::CurrentTimeFormatter do
  include ActiveSupport::Testing::TimeHelpers

  let(:account) { create(:account) }
  let(:jivo_inbox) { create(:jivo_inbox, account: account) }
  let(:assistant) { jivo_inbox.jivo_assistant }
  let(:inbox) { jivo_inbox.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  around { |example| travel_to(Time.utc(2026, 12, 26, 11, 40)) { example.run } }

  def runner_state(for_conversation)
    Jivo::Assistant::AgentRunnerService.new(assistant: assistant, conversation: for_conversation).send(:build_state)
  end

  def assistant_prompt(state)
    Jivo::Prompts::AssistantPrompt.new(assistant: assistant, state: state).render
  end

  it 'uses the inbox time zone when it is set' do
    inbox.update!(timezone: 'Asia/Manila')

    prompt = assistant_prompt(runner_state(conversation))

    expect(prompt).to include('It is now Saturday, 26 December 2026, 19:40 (Asia/Manila, UTC+08:00)')
  end

  it 'falls back to the account reporting time zone when the inbox is still on the UTC default' do
    account.update!(reporting_timezone: 'Europe/London')

    expect(runner_state(conversation)[:time_zone]).to eq('Europe/London')
    expect(assistant_prompt(runner_state(conversation))).to include('11:40 (Europe/London, UTC+00:00)')
  end

  it 'falls back to UTC when nothing is set, for example in the Playground' do
    prompt = assistant_prompt(runner_state(nil))

    expect(prompt).to include('It is now Saturday, 26 December 2026, 11:40 (Etc/UTC, UTC+00:00)')
  end

  it 'adds the same section to scenario prompts' do
    scenario = JivoScenario.new(jivo_assistant: assistant, title: 'Visa', description: 'visa', instruction: 'Help with visas')

    prompt = Jivo::Prompts::ScenarioPrompt.new(scenario: scenario, state: { time_zone: 'Asia/Dubai' }).render

    expect(prompt).to include('It is now Saturday, 26 December 2026, 15:40 (Asia/Dubai, UTC+04:00)')
  end
end
