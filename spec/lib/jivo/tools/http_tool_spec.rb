require 'rails_helper'

RSpec.describe Jivo::Tools::HttpTool do
  let(:account) { create(:account) }
  let(:assistant) { create(:jivo_assistant, account: account) }
  let(:custom_tool) do
    JivoCustomTool.create!(
      account: account, title: 'Quote', http_method: 'GET',
      endpoint_url: 'https://api.example.com/quote', assistant_ids: [assistant.id]
    )
  end
  let(:tool) { described_class.new(assistant, custom_tool) }

  before { stub_request(:get, 'https://api.example.com/quote').to_return(status: 200, body: 'ok') }

  it 'connects to the checked address even when a host rotates its addresses between lookups' do
    allow(Resolv).to receive(:getaddresses).with('api.example.com').and_return(['104.21.23.41'], ['172.67.208.207'])
    pinned = []
    allow_any_instance_of(Net::HTTP).to receive(:ipaddr=).and_wrap_original do |original, ip| # rubocop:disable RSpec/AnyInstance
      pinned << ip
      original.call(ip)
    end

    expect(tool.perform(nil)).to eq('ok')
    expect(pinned).to eq(['104.21.23.41'])
  end

  it 'prefers an IPv4 address' do
    allow(Resolv).to receive(:getaddresses).and_return(['2606:4700::6815:172e', '104.21.23.41'])

    expect(Jivo::Tools::DnsValidator.new('api.example.com').validate!.ip_address.to_s).to eq('104.21.23.41')
  end

  it 'refuses a host that resolves to a private address' do
    allow(Resolv).to receive(:getaddresses).and_return(['0.0.0.0'])

    expect(tool.perform(nil)).to eq('An error occurred while executing the request')
    expect(a_request(:get, 'https://api.example.com/quote')).not_to have_been_made
  end
end
