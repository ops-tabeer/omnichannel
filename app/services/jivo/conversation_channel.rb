# Tells JIVO which channel a conversation is on, so it does not ask a WhatsApp customer for
# the WhatsApp number it is already talking to (2026-12-30, conv #268708 on inbox 183).
# WhatsApp numbers connected through the Evolution gateway are API inboxes marked with
# `evolution_api` in the channel's additional_attributes.
class Jivo::ConversationChannel
  NOTES = {
    'whatsapp' => 'This chat is on WhatsApp. The customer is writing from their own WhatsApp number%<number>s, so they have ' \
                  'already given it in this conversation. For every rule about contact details, the WhatsApp number or a ' \
                  'phone number (including the flight link), treat their contact details as collected: never ask for a ' \
                  'WhatsApp number, phone number or email, and go straight to the next step.',
    'website' => 'This chat is on our website chat.',
    'messenger' => 'This chat is on Facebook Messenger or Instagram.'
  }.freeze

  CHANNEL_TYPES = {
    'Channel::Whatsapp' => 'whatsapp',
    'Channel::WebWidget' => 'website',
    'Channel::FacebookPage' => 'messenger',
    'Channel::Instagram' => 'messenger'
  }.freeze

  def self.for(inbox)
    return if inbox.nil?
    return inbox.channel.additional_attributes&.dig('evolution_api') ? 'whatsapp' : nil if inbox.channel_type == 'Channel::Api'

    CHANNEL_TYPES[inbox.channel_type]
  end

  def self.note(inbox, phone_number = nil)
    note = NOTES[self.for(inbox)]
    return note unless note&.include?('%<number>s')

    format(note, number: phone_number.present? ? ", #{phone_number}" : '')
  end
end
