require 'rails_helper'

RSpec.describe Jivo::ModelSettings do
  def set_config(name, value)
    InstallationConfig.where(name: name).first_or_initialize.update!(value: value)
  end

  describe 'defaults' do
    it 'uses the built-in models when the settings are blank' do
      expect(described_class.default_model).to eq('gpt-4.1-mini')
      expect(described_class.translation_model).to eq('gpt-4.1-mini')
      expect(described_class.image_model).to eq('gpt-4o-mini')
      expect(described_class.transcription_model).to eq('gpt-4o-mini-transcribe')
    end

    it 'ships the same values pre-filled in the installation config' do
      seeded = YAML.load_file(Rails.root.join('config/installation_config.yml')).to_h { |c| [c['name'], c['value']] }

      expect(seeded.values_at('JIVO_DEFAULT_MODEL', 'JIVO_TRANSLATION_MODEL', 'JIVO_IMAGE_MODEL', 'JIVO_TRANSCRIPTION_MODEL'))
        .to eq(%w[gpt-4.1-mini gpt-4.1-mini gpt-4o-mini gpt-4o-mini-transcribe])
    end
  end

  describe 'settings' do
    it 'reads each model from its own installation config' do
      set_config('JIVO_DEFAULT_MODEL', 'gpt-4.1')
      set_config('JIVO_TRANSLATION_MODEL', 'gpt-4o-mini')
      set_config('JIVO_IMAGE_MODEL', 'gpt-4.1')
      set_config('JIVO_TRANSCRIPTION_MODEL', 'gpt-4o-transcribe')

      expect(described_class.default_model).to eq('gpt-4.1')
      expect(described_class.translation_model).to eq('gpt-4o-mini')
      expect(described_class.image_model).to eq('gpt-4.1')
      expect(described_class.transcription_model).to eq('gpt-4o-transcribe')
    end

    it 'keeps images on gpt-4o-mini when the image setting is a model that cannot read images' do
      set_config('JIVO_IMAGE_MODEL', 'gpt-4.1-nano')
      expect(described_class.image_model).to eq('gpt-4o-mini')
    end

    it 'changing the translation model does not change image reading' do
      set_config('JIVO_TRANSLATION_MODEL', 'gpt-4.1')
      expect(described_class.image_model).to eq('gpt-4o-mini')
    end
  end

  it 'ignores surrounding spaces in a setting' do
    set_config('JIVO_TRANSLATION_MODEL', '  gpt-4o-mini ')
    expect(described_class.translation_model).to eq('gpt-4o-mini')
  end

  describe 'assistants' do
    let(:assistant) { create(:jivo_assistant) }

    it 'uses the default model setting only when the assistant has no model chosen' do
      set_config('JIVO_DEFAULT_MODEL', 'gpt-4.1')
      expect(assistant.model).to eq('gpt-4.1')

      assistant.update!(config: assistant.config.merge('openai_model' => 'gpt-4o-mini'))
      expect(assistant.model).to eq('gpt-4o-mini')
    end

    it 'keeps the vision check on the assistant model' do
      assistant.update!(config: assistant.config.merge('openai_model' => 'gpt-4.1-nano'))
      expect(assistant.vision_capable?).to be(false)
    end
  end

  describe 'voice-note transcription' do
    let(:assistant) { create(:jivo_assistant) }
    let(:service) { Jivo::Messages::AudioTranscriptionService.new(attachment: instance_double(Attachment), assistant: assistant) }

    before { allow(service).to receive(:write_audio_to_temp_file).and_return('/tmp/jivo-spec-audio.ogg') }

    it 'calls only the default model, with no whisper-1 call' do
      allow(service).to receive(:post_to_whisper).and_return('hello')

      expect(service.send(:transcribe)).to eq('hello')
      expect(service).to have_received(:post_to_whisper).once.with('/tmp/jivo-spec-audio.ogg', model: 'gpt-4o-mini-transcribe')
    end

    it 'retries once with the default when a configured model fails' do
      set_config('JIVO_TRANSCRIPTION_MODEL', 'some-new-transcribe')
      allow(service).to receive(:post_to_whisper).with(anything, model: 'some-new-transcribe').and_raise('404')
      allow(service).to receive(:post_to_whisper).with(anything, model: 'gpt-4o-mini-transcribe').and_return('hello')

      expect(service.send(:transcribe)).to eq('hello')
    end
  end
end
