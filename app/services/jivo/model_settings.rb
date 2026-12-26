# OpenAI models JIVO uses outside the per-assistant "OpenAI Model" field. Each job has its own Super Admin
# installation config, pre-filled with today's model; it changes without a deploy and a blank value falls
# back to the same default.
# The embedding model is deliberately not here: stored FAQ vectors only match the model that made them.
module Jivo::ModelSettings
  DEFAULT_MODEL = 'gpt-4.1-mini'.freeze
  TRANSLATION_MODEL = 'gpt-4.1-mini'.freeze
  IMAGE_MODEL = 'gpt-4o-mini'.freeze
  TRANSCRIPTION_MODEL = 'gpt-4o-mini-transcribe'.freeze

  NON_VISION_MODEL_PATTERNS = [
    /\Agpt-3\.5/i,
    /\Atext-/i,
    /\Ao1-mini/i,
    /\Agpt-4-0314/i,
    /\Agpt-4-0613/i,
    /-instruct\z/i,
    /-nano\b/i
  ].freeze

  module_function

  # An assistant with no model chosen.
  def default_model
    setting('JIVO_DEFAULT_MODEL', DEFAULT_MODEL)
  end

  # FAQ search translation, on every customer message.
  def translation_model
    setting('JIVO_TRANSLATION_MODEL', TRANSLATION_MODEL)
  end

  # Reading images customers send. A model that cannot read images keeps the default instead.
  def image_model
    model = setting('JIVO_IMAGE_MODEL', IMAGE_MODEL)
    vision_capable?(model) ? model : IMAGE_MODEL
  end

  # Voice notes.
  def transcription_model
    setting('JIVO_TRANSCRIPTION_MODEL', TRANSCRIPTION_MODEL)
  end

  def vision_capable?(model)
    NON_VISION_MODEL_PATTERNS.none? { |pattern| pattern.match?(model.to_s) }
  end

  def setting(name, fallback)
    InstallationConfig.find_by(name: name)&.value.to_s.strip.presence || fallback
  end
end
