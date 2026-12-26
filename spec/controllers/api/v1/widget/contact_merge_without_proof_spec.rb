require 'rails_helper'

# A visitor must not be joined to another customer's contact just by typing that customer's
# phone, email or identifier. Only set_user with a valid identifier_hash proves who they are.
RSpec.describe 'Widget contact merge without proof', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account, hmac_mandatory: true) }
  let(:inbox) { web_widget.inbox }
  let(:b_phone) { '+971500000001' }
  let(:b_email) { 'customer-b@example.com' }
  let!(:contact_b) do
    create(:contact, account: account, name: 'Customer B', identifier: 'user-b', email: b_email, phone_number: b_phone,
                     custom_attributes: { 'passport' => 'B-PASSPORT' })
  end
  let!(:contact_inbox_b) { create(:contact_inbox, contact: contact_b, inbox: inbox, hmac_verified: true) }
  let!(:contact_a) { create(:contact, account: account, name: 'Customer A', identifier: 'user-a', email: nil, phone_number: nil) }
  let!(:contact_inbox_a) { create(:contact_inbox, contact: contact_a, inbox: inbox, hmac_verified: true) }
  let!(:contact_guest) { create(:contact, account: account, name: nil, email: nil, phone_number: nil) }
  let!(:contact_inbox_guest) { create(:contact_inbox, contact: contact_guest, inbox: inbox, hmac_verified: false) }

  before do
    conversation_b = create(:conversation, account: account, inbox: inbox, contact: contact_b, contact_inbox: contact_inbox_b)
    create(:message, account: account, inbox: inbox, conversation: conversation_b, message_type: :incoming,
                     sender: contact_b, content: 'B secret booking details')
  end

  def token_for(contact_inbox)
    Widget::TokenService.new(payload: { source_id: contact_inbox.source_id, inbox_id: inbox.id }).generate_token
  end

  def hash_for(identifier)
    OpenSSL::HMAC.hexdigest('sha256', web_widget.hmac_token, identifier)
  end

  def start_chat(contact_inbox, contact_params, content)
    post '/api/v1/widget/conversations',
         headers: { 'X-Auth-Token' => token_for(contact_inbox) },
         params: { website_token: web_widget.website_token, contact: contact_params, message: { content: content } },
         as: :json
  end

  def visible_message_texts(contact_inbox)
    get '/api/v1/widget/messages',
        headers: { 'X-Auth-Token' => token_for(contact_inbox) },
        params: { website_token: web_widget.website_token },
        as: :json
    response.parsed_body['payload'].pluck('content')
  end

  # Everything sent to this visitor's realtime channel while the block runs, as JSON text.
  def broadcasts_to(contact_inbox, &)
    sent = []
    allow(ActionCable.server).to receive(:broadcast) do |token, payload|
      sent << payload.to_json if token == contact_inbox.pubsub_token
    end
    perform_enqueued_jobs(only: ActionCableBroadcastJob, &)
    sent.join("\n")
  end

  def widget_messages_body(contact_inbox)
    get '/api/v1/widget/messages',
        headers: { 'X-Auth-Token' => token_for(contact_inbox) },
        params: { website_token: web_widget.website_token },
        as: :json
    response.body
  end

  def expect_no_trace_of(text_blob, person)
    [person.name, person.email, person.phone_number].compact.each { |value| expect(text_blob).not_to include(value) }
  end

  def agent_notes(conversation)
    conversation.messages.where(private: true).pluck(:content)
  end

  def expect_not_joined
    expect_both_contacts_kept
    expect(visible_message_texts(contact_inbox_a)).not_to include('B secret booking details')
  end

  def expect_both_contacts_kept
    expect(Contact.where(id: [contact_a.id, contact_b.id]).count).to eq(2)
    expect(contact_inbox_a.reload.contact_id).to eq(contact_a.id)
    expect(contact_inbox_b.reload.contact_id).to eq(contact_b.id)
  end

  describe 'pre-chat form with another identified customer details' do
    it 'does not join A to B when A types B phone' do
      sent = broadcasts_to(contact_inbox_a) { start_chat(contact_inbox_a, { name: 'Customer A', phone_number: b_phone }, 'A hello') }

      expect(response).to have_http_status(:success)
      expect_no_trace_of(response.body, contact_b)
      expect(sent).to include('conversation.created')
      expect_no_trace_of(sent, contact_b)
      expect_not_joined
      expect(visible_message_texts(contact_inbox_b)).not_to include('A hello')
      expect(contact_a.reload.phone_number).to be_nil
      expect(contact_b.reload.phone_number).to eq(b_phone)
      a_conversation = Conversation.find_by!(contact_inbox_id: contact_inbox_a.id)
      expect(a_conversation.contact_id).to eq(contact_a.id)
      expect(a_conversation.messages.pluck(:content)).to include('A hello')
    end

    it 'keeps the phone A typed for the agent only' do
      start_chat(contact_inbox_a, { name: 'Customer A', phone_number: b_phone }, 'A hello')

      a_conversation = Conversation.find_by!(contact_inbox_id: contact_inbox_a.id)
      expect(agent_notes(a_conversation).join).to include(b_phone)
      expect(widget_messages_body(contact_inbox_a)).not_to include(b_phone)
    end

    it 'does not join A to B when A types B email' do
      start_chat(contact_inbox_a, { name: 'Customer A', email: b_email }, 'A hello')

      expect(response).to have_http_status(:success)
      expect_not_joined
      expect(visible_message_texts(contact_inbox_b)).not_to include('A hello')
      expect(contact_a.reload.email).to be_nil
    end
  end

  describe 'input_email box with another identified customer email' do
    it 'does not join A to B' do
      conversation_a = create(:conversation, account: account, inbox: inbox, contact: contact_a, contact_inbox: contact_inbox_a)
      email_box = create(:message, content_type: 'input_email', account: account, inbox: inbox, conversation: conversation_a)

      put api_v1_widget_message_url(email_box.id),
          params: { website_token: web_widget.website_token, contact: { email: b_email } },
          headers: { 'X-Auth-Token' => token_for(contact_inbox_a) },
          as: :json

      expect(response).to have_http_status(:success)
      expect_not_joined
      expect(contact_a.reload.email).to be_nil
      expect(agent_notes(conversation_a).join).to include(b_email)
    end
  end

  describe 'PATCH /api/v1/widget/contact with another customer details' do
    [
      ['phone', { phone_number: '+971500000001' }],
      ['email', { email: 'customer-b@example.com' }],
      ['identifier', { identifier: 'user-b' }]
    ].each do |label, details|
      it "does not join a guest to B by #{label}" do
        patch '/api/v1/widget/contact',
              headers: { 'X-Auth-Token' => token_for(contact_inbox_guest) },
              params: { website_token: web_widget.website_token }.merge(details),
              as: :json

        expect(response).to have_http_status(:success)
        expect(Contact.exists?(contact_guest.id)).to be(true)
        expect(contact_inbox_guest.reload.contact_id).to eq(contact_guest.id)
        expect(contact_inbox_b.reload.contact_id).to eq(contact_b.id)
        expect(contact_guest.reload.identifier).to be_nil
      end

      it "does not join A to B by #{label}" do
        patch '/api/v1/widget/contact',
              headers: { 'X-Auth-Token' => token_for(contact_inbox_a) },
              params: { website_token: web_widget.website_token }.merge(details),
              as: :json

        expect(response).to have_http_status(:success)
        expect_not_joined
        expect(contact_a.reload.identifier).to eq('user-a')
      end
    end
  end

  describe 'details of a plain contact (WhatsApp only, no identifier)' do
    let!(:plain) do
      create(:contact, account: account, name: 'Plain WhatsApp Person', identifier: nil, email: 'plain-person@example.com',
                       phone_number: '+971500000055')
    end

    before { create(:contact_inbox, contact: plain, inbox: create(:channel_api, account: account).inbox, hmac_verified: false) }

    it 'does not join a guest who types that phone, and leaks nothing to the guest' do
      sent = broadcasts_to(contact_inbox_guest) { start_chat(contact_inbox_guest, { name: 'Guest', phone_number: '+971500000055' }, 'hi') }

      expect(response).to have_http_status(:success)
      expect(contact_inbox_guest.reload.contact_id).to eq(contact_guest.id)
      expect(Contact.exists?(plain.id)).to be(true)
      expect(contact_guest.reload.phone_number).to be_nil
      expect_no_trace_of(response.body, plain)
      expect(sent).to include('conversation.created')
      expect_no_trace_of(sent, plain)
      expect_no_trace_of(widget_messages_body(contact_inbox_guest), plain)
    end

    it 'shows the typed phone to the agent only' do
      start_chat(contact_inbox_guest, { name: 'Guest', phone_number: '+971500000055' }, 'hi')

      guest_conversation = Conversation.find_by!(contact_inbox_id: contact_inbox_guest.id)
      expect(agent_notes(guest_conversation)).to include(a_string_including('+971500000055', 'not confirmed'))
      expect(widget_messages_body(contact_inbox_guest)).not_to include('+971500000055')
    end

    [%w[phone phone_number +971500000055], %w[email email plain-person@example.com]].each do |label, key, value|
      it "does not join on set_user with a valid proof and that #{label}" do
        guest_conversation = create(:conversation, account: account, inbox: inbox, contact: contact_guest,
                                                   contact_inbox: contact_inbox_guest)
        sent = broadcasts_to(contact_inbox_guest) do
          patch '/api/v1/widget/contact/set_user',
                headers: { 'X-Auth-Token' => token_for(contact_inbox_guest) },
                params: { website_token: web_widget.website_token, identifier: 'user-g', identifier_hash: hash_for('user-g') }.merge(key => value),
                as: :json
          expect(response).to have_http_status(:success)
          expect_no_trace_of(response.body, plain)
          start_chat(contact_inbox_guest, { name: 'Guest' }, 'after sign in')
        end

        expect(contact_inbox_guest.reload.contact_id).to eq(contact_guest.id)
        expect(contact_guest.reload.identifier).to eq('user-g')
        expect(plain.reload.identifier).to be_nil
        expect_no_trace_of(response.body, plain)
        expect_no_trace_of(widget_messages_body(contact_inbox_guest), plain)
        expect(sent).to include('conversation.created')
        expect_no_trace_of(sent, plain)
        expect(agent_notes(guest_conversation).join).to include(value)
      end
    end

    it 'does not join a verified visitor who types that phone' do
      start_chat(contact_inbox_a, { name: 'Customer A', phone_number: '+971500000055' }, 'A hello')

      expect(response).to have_http_status(:success)
      expect(contact_inbox_a.reload.contact_id).to eq(contact_a.id)
      expect(plain.reload.identifier).to be_nil
    end
  end

  describe 'POST /api/v1/widget/conversations response' do
    it 'does not return the contact personal details' do
      start_chat(contact_inbox_guest, { name: 'Guest', email: 'guest@example.com', phone_number: '+971500000099' }, 'hi')

      expect(response).to have_http_status(:success)
      contact_json = response.parsed_body['contact']
      %w[name email phone_number identifier custom_attributes additional_attributes].each do |key|
        expect(contact_json).not_to have_key(key)
      end
      expect(contact_json['id']).to eq(contact_guest.id)
      expect(contact_json['has_email']).to be(true)
    end
  end

  describe 'behaviour that must keep working' do
    it 'saves a new phone for a guest' do
      start_chat(contact_inbox_guest, { name: 'Guest', phone_number: '+971500000077' }, 'hi')

      expect(response).to have_http_status(:success)
      expect(contact_guest.reload.phone_number).to eq('+971500000077')
    end

    it 'shows the earlier chat when B signs in with a valid proof on a second browser' do
      new_browser = create(:contact_inbox, contact: create(:contact, account: account), inbox: inbox)

      patch '/api/v1/widget/contact/set_user',
            headers: { 'X-Auth-Token' => token_for(new_browser) },
            params: { website_token: web_widget.website_token, identifier: 'user-b', identifier_hash: hash_for('user-b') },
            as: :json

      expect(response).to have_http_status(:success)
      expect(new_browser.reload.contact_id).to eq(contact_b.id)
      expect(visible_message_texts(new_browser)).to include('B secret booking details')
    end

    it 'joins B on a second browser when set_user also sends B own email and phone, with no unconfirmed note' do
      new_browser = create(:contact_inbox, contact: create(:contact, account: account), inbox: inbox)

      patch '/api/v1/widget/contact/set_user',
            headers: { 'X-Auth-Token' => token_for(new_browser) },
            params: { website_token: web_widget.website_token, identifier: 'user-b', identifier_hash: hash_for('user-b'),
                      email: b_email, phone_number: b_phone },
            as: :json

      expect(response).to have_http_status(:success)
      expect(new_browser.reload.contact_id).to eq(contact_b.id)
      expect(contact_b.reload.attributes.slice('email', 'phone_number')).to eq('email' => b_email, 'phone_number' => b_phone)
      expect(Message.where(conversation_id: contact_b.conversations.select(:id), private: true)).to be_empty
    end

    it 'keeps the chat a guest started after the guest signs in with a valid proof' do
      start_chat(contact_inbox_guest, { name: 'Guest' }, 'guest question')

      patch '/api/v1/widget/contact/set_user',
            headers: { 'X-Auth-Token' => token_for(contact_inbox_guest) },
            params: { website_token: web_widget.website_token, identifier: 'user-c', identifier_hash: hash_for('user-c') },
            as: :json

      expect(response).to have_http_status(:success)
      expect(contact_guest.reload.identifier).to eq('user-c')
      expect(visible_message_texts(contact_inbox_guest)).to include('guest question')
    end

    it 'rejects set_user with a wrong proof' do
      patch '/api/v1/widget/contact/set_user',
            headers: { 'X-Auth-Token' => token_for(contact_inbox_guest) },
            params: { website_token: web_widget.website_token, identifier: 'user-b', identifier_hash: 'wrong' },
            as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(contact_inbox_guest.reload.contact_id).to eq(contact_guest.id)
    end
  end
end
