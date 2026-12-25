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
      start_chat(contact_inbox_a, { name: 'Customer A', phone_number: b_phone }, 'A hello')

      expect(response).to have_http_status(:success)
      expect_not_joined
      expect(visible_message_texts(contact_inbox_b)).not_to include('A hello')
      expect(contact_a.reload.phone_number).to be_nil
      expect(contact_b.reload.phone_number).to eq(b_phone)
      a_conversation = Conversation.find_by!(contact_inbox_id: contact_inbox_a.id)
      expect(a_conversation.contact_id).to eq(contact_a.id)
      expect(a_conversation.messages.pluck(:content)).to include('A hello')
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

  describe 'verified visitor with a plain contact phone' do
    it 'does not join A to a plain WhatsApp contact' do
      whatsapp_inbox = create(:channel_api, account: account).inbox
      plain = create(:contact, account: account, identifier: nil, email: nil, phone_number: '+971500000066')
      create(:contact_inbox, contact: plain, inbox: whatsapp_inbox, hmac_verified: false)

      start_chat(contact_inbox_a, { name: 'Customer A', phone_number: '+971500000066' }, 'A hello')

      expect(response).to have_http_status(:success)
      expect(contact_inbox_a.reload.contact_id).to eq(contact_a.id)
      expect(Contact.exists?(plain.id)).to be(true)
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

    it 'still joins a guest to a plain WhatsApp contact with that phone' do
      whatsapp_inbox = create(:channel_api, account: account).inbox
      plain = create(:contact, account: account, identifier: nil, email: nil, phone_number: '+971500000055')
      create(:contact_inbox, contact: plain, inbox: whatsapp_inbox, hmac_verified: false)

      start_chat(contact_inbox_guest, { name: 'Guest', phone_number: '+971500000055' }, 'hi')

      expect(response).to have_http_status(:success)
      expect(contact_inbox_guest.reload.contact_id).to eq(plain.id)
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
