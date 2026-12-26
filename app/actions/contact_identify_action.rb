# retain_original_contact_name: false / true
# In case of setUser we want to update the name of the identified contact,
# which is the default behaviour
#
# But, In case of contact merge during prechat form contact update.
# We don't want to update the name of the identified original contact.

#
# verified: true only when the caller proved the identifier (set_user / public API with a valid
# identifier_hash). Only a verified identifier joins the visitor to another contact. The proof signs
# the identifier alone, so an email or phone number that belongs to another contact never joins:
# it is left out and kept in unconfirmed_details for the caller to show agents.

class ContactIdentifyAction
  include UrlHelper
  pattr_initialize [:contact!, :params!, :verified!, { retain_original_contact_name: false, discard_invalid_attrs: false }]

  attr_reader :unconfirmed_details

  def perform
    @attributes_to_update = [:identifier, :name, :email, :phone_number]
    @unconfirmed_details = {}

    ActiveRecord::Base.transaction do
      merge_if_existing_identified_contact
      hold_back_if_used_by_another_contact(:email, existing_email_contact)
      hold_back_if_used_by_another_contact(:phone_number, existing_phone_number_contact)
      update_contact
    end
    @contact
  end

  private

  def account
    @account ||= @contact.account
  end

  def merge_if_existing_identified_contact
    existing_contact = existing_identified_contact
    return if existing_contact.blank? || existing_contact.id == @contact.id
    return hold_back(:identifier) unless verified

    process_contact_merge(existing_contact)
  end

  # Checked after the identifier merge, so a value of the contact the visitor just joined is kept.
  def hold_back_if_used_by_another_contact(key, existing_contact)
    hold_back(key) if existing_contact.present? && existing_contact.id != @contact.id
  end

  def process_contact_merge(mergee_contact)
    @contact = merge_contact(mergee_contact, @contact)
    @attributes_to_update.delete(:name) if retain_original_contact_name
  end

  def existing_identified_contact
    return if params[:identifier].blank?

    @existing_identified_contact ||= account.contacts.find_by(identifier: params[:identifier])
  end

  def existing_email_contact
    return if params[:email].blank?

    @existing_email_contact ||= account.contacts.from_email(params[:email])
  end

  def existing_phone_number_contact
    return if params[:phone_number].blank?

    @existing_phone_number_contact ||= account.contacts.find_by(phone_number: params[:phone_number])
  end

  # Leave the value out (it is unique per account) and carry on, without revealing it is known.
  def hold_back(key)
    @attributes_to_update.delete(key)
    @unconfirmed_details[key] = params[key] if %i[email phone_number].include?(key)
  end

  def update_contact
    @contact.attributes = params.slice(*@attributes_to_update).reject do |_k, v|
      v.blank?
    end.merge({ custom_attributes: custom_attributes, additional_attributes: additional_attributes })
    # blank identifier or email will throw unique index error
    # TODO: replace reject { |_k, v| v.blank? } with compact_blank when rails is upgraded
    @contact.discard_invalid_attrs if discard_invalid_attrs
    @contact.save! if @contact.changed?
    enqueue_avatar_job
  end

  def enqueue_avatar_job
    return unless params[:avatar_url].present? && !@contact.avatar.attached?
    return unless url_valid?(params[:avatar_url])

    Avatar::AvatarFromUrlJob.perform_later(@contact, params[:avatar_url])
  end

  def merge_contact(base_contact, merge_contact)
    return base_contact if base_contact.id == merge_contact.id

    ContactMergeAction.new(
      account: account,
      base_contact: base_contact,
      mergee_contact: merge_contact
    ).perform
  end

  def custom_attributes
    return @contact.custom_attributes if params[:custom_attributes].blank?

    (@contact.custom_attributes || {}).deep_merge(params[:custom_attributes].stringify_keys)
  end

  def additional_attributes
    return @contact.additional_attributes if params[:additional_attributes].blank?

    (@contact.additional_attributes || {}).deep_merge(params[:additional_attributes].stringify_keys)
  end
end
