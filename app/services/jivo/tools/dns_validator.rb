class Jivo::Tools::DnsValidator
  PRIVATE_IP_RANGES = [
    IPAddr.new('0.0.0.0/8'),
    IPAddr.new('127.0.0.0/8'),
    IPAddr.new('10.0.0.0/8'),
    IPAddr.new('172.16.0.0/12'),
    IPAddr.new('192.168.0.0/16'),
    IPAddr.new('169.254.0.0/16'),
    IPAddr.new('::1'),
    IPAddr.new('fc00::/7'),
    IPAddr.new('fe80::/10')
  ].freeze

  class Error < StandardError; end
  class PrivateIpBlocked < Error; end
  class ResolutionFailed < Error; end

  attr_reader :hostname, :ip_address

  def initialize(hostname)
    @hostname = hostname
  end

  # Resolves the host once and checks the address is public. The caller must connect to
  # ip_address (not the hostname), so the request cannot reach an address that was not checked.
  def validate!
    @ip_address = resolve_ip
    ensure_public!(@ip_address)
    self
  end

  private

  # Prefers IPv4: the connection goes to this one address, and our Docker hosts may lack IPv6.
  def resolve_ip
    addresses = Resolv.getaddresses(@hostname).map { |address| IPAddr.new(address) }
    raise Resolv::ResolvError, 'no address' if addresses.empty?

    addresses.find(&:ipv4?) || addresses.first
  rescue Resolv::ResolvError, SocketError => e
    raise ResolutionFailed, "DNS resolution failed for #{@hostname}: #{e.message}"
  end

  def ensure_public!(ip)
    return unless PRIVATE_IP_RANGES.any? { |range| range.include?(ip) }

    raise PrivateIpBlocked, "Request blocked: #{@hostname} resolves to private IP address #{ip}"
  end
end
