require 'rails_helper'

RSpec.describe Jivo::ConversationChannel do
  let(:account) { create(:account) }

  def api_inbox(attributes)
    create(:inbox, account: account, channel: create(:channel_api, account: account, additional_attributes: attributes))
  end

  it 'treats a WhatsApp gateway inbox as WhatsApp' do
    expect(described_class.for(api_inbox('evolution_api' => true))).to eq('whatsapp')
    expect(described_class.note(api_inbox('evolution_api' => true))).to include('never ask for a WhatsApp number')
  end

  it 'puts the customer number in the WhatsApp note' do
    note = described_class.note(api_inbox('evolution_api' => true), '+971501234567')

    expect(note).to include('own WhatsApp number, +971501234567, so they have already given it')
  end

  it 'does not treat a plain API inbox as WhatsApp' do
    expect(described_class.for(api_inbox({}))).to be_nil
  end

  it 'names the website chat' do
    inbox = create(:inbox, account: account, channel: create(:channel_widget, account: account))

    expect(described_class.for(inbox)).to eq('website')
  end

  it 'tells the reply prompt that the chat is on WhatsApp' do
    inbox = api_inbox('evolution_api' => true)
    assistant = create(:jivo_assistant, account: account)
    conversation = create(:conversation, account: account, inbox: inbox)

    state = Jivo::Assistant::AgentRunnerService.new(assistant: assistant, conversation: conversation).send(:build_state)
    prompt = Jivo::Prompts::AssistantPrompt.new(assistant: assistant, state: state).render

    expect(prompt).to include('This chat is on WhatsApp.')
  end
end
