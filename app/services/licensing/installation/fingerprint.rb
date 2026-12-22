require 'socket'
require 'uri'

# Environment fingerprint used for the optional binding of a license to a host.
# A license only constrains the keys present in its `binding` object, so hard hardware
# locking (machine_id) is opt-in per license.
class Licensing::Installation::Fingerprint
  MACHINE_ID_PATHS = ['/etc/machine-id', '/var/lib/dbus/machine-id'].freeze

  def self.current
    {
      'hostname' => Socket.gethostname.to_s.downcase,
      'machine_id' => machine_id,
      'domain' => domain
    }
  end

  # Keys of `binding` that do not match this environment.
  def self.mismatches(binding, current = self.current)
    return [] unless binding.is_a?(Hash)

    binding.filter_map do |key, expected|
      next if expected.blank?

      actual = current[key.to_s].to_s
      key.to_s unless matches?(key.to_s, expected.to_s.downcase, actual.downcase)
    end
  end

  def self.matches?(key, expected, actual)
    return actual.end_with?(expected[1..]) if key == 'domain' && expected.start_with?('*.')

    expected == actual
  end

  def self.machine_id
    path = ENV['MACHINE_ID_PATH'].presence || MACHINE_ID_PATHS.find { |p| File.readable?(p) }
    path && File.read(path).strip
  rescue SystemCallError
    nil
  end

  def self.domain
    URI.parse(ENV.fetch('FRONTEND_URL', '')).host.to_s.downcase
  rescue URI::InvalidURIError
    ''
  end
end
