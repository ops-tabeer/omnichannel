# OpenAI models JIVO uses outside the per-assistant "OpenAI Model" field. Each one is a Super Admin
# installation config, so it can change without a deploy; the default applies when it is blank.
# The embedding model is deliberately not here: stored FAQ vectors only match the model that made them.
module Jivo::ModelSettings
  DEFAULT_MODEL = 'gpt-4.1-mini'.freeze
  UTILITY_MODEL = 'gpt-4.1-mini'.freeze
  TRANSCRIPTION_MODEL = 'gpt-4o-mini-transcribe'.freeze
  # Image reading keeps this model unless JIVO_UTILITY_MODEL is set to a model that can read images.
  VISION_MODEL = 'gpt-4o-mini'.freeze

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

  # FAQ search translation and image reading.
  def utility_model
    setting('JIVO_UTILITY_MODEL', UTILITY_MODEL)
  end

  def vision_model
    configured = setting('JIVO_UTILITY_MODEL', nil)
    configured.present? && vision_capable?(configured) ? configured : VISION_MODEL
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
