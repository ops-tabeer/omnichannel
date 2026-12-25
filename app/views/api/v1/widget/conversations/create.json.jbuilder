json.id @conversation.display_id
json.inbox_id @conversation.inbox_id
json.contact_last_seen_at @conversation.contact_last_seen_at.to_i
json.status @conversation.status
json.messages do
  json.array! @conversation.messages.chat do |message|
    json.partial! 'api/v1/models/widget_message', resource: message
  end
end
json.custom_attributes @conversation.custom_attributes
# Only what the widget needs, as in contacts/show: typed details may match another customer.
json.contact do
  json.id @conversation.contact.id
  json.has_email @conversation.contact.email.present?
  json.has_name @conversation.contact.name.present?
  json.has_phone_number @conversation.contact.phone_number.present?
end
