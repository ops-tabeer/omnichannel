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

  describe 'date lookup' do
    def lookup_at(time, for_conversation = nil)
      travel_back
      travel_to(time)
      assistant_prompt(runner_state(for_conversation))
    end

    it 'lists the last 60 days as passed and maps other dates to the year they next occur' do
      prompt = assistant_prompt(runner_state(nil))

      expect(prompt).to include('- PASSED: 27 October 2026 to 25 December 2026, with or without the year')
      expect(prompt).to include('A date without a year means: 26 December to 31 December = 2026; 1 January to 26 October = 2027.')
    end

    it 'keeps every coming date in this year when the passed window started last year' do
      prompt = lookup_at(Time.utc(2027, 1, 15, 9))

      expect(prompt).to include('- PASSED: 16 November 2026 to 14 January 2027')
      expect(prompt).to include('A date without a year means: 15 January to 15 November = 2027.')
    end

    it 'covers the rest of the year when the passed window starts on 1 January' do
      prompt = lookup_at(Time.utc(2027, 3, 2, 9))

      expect(prompt).to include('- PASSED: 1 January 2027 to 1 March 2027')
      expect(prompt).to include('A date without a year means: 2 March to 31 December = 2027.')
    end

    it 'follows the conversation time zone across midnight' do
      inbox.update!(timezone: 'Asia/Manila')

      prompt = lookup_at(Time.utc(2026, 12, 26, 18), conversation)

      expect(prompt).to include('- PASSED: 28 October 2026 to 26 December 2026')
    end
  end

  it 'adds the same section to scenario prompts' do
    scenario = JivoScenario.new(jivo_assistant: assistant, title: 'Visa', description: 'visa', instruction: 'Help with visas')

    prompt = Jivo::Prompts::ScenarioPrompt.new(scenario: scenario, state: { time_zone: 'Asia/Dubai' }).render

    expect(prompt).to include('It is now Saturday, 26 December 2026, 15:40 (Asia/Dubai, UTC+04:00)')
  end
end
