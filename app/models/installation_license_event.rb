# == Schema Information
#
# Table name: installation_license_events
#
#  id         :bigint           not null, primary key
#  created_at :datetime         not null
#  data       :jsonb            not null
#  event_hash :string           not null
#  event_type :string           not null
#  prev_hash  :string           not null
#  license_id :string
#
# Indexes
#
#  index_installation_license_events_on_event_hash  (event_hash) UNIQUE
#
# Append-only audit log. Every row commits to the previous one (hash chain), so editing or
# deleting a past row is detectable with `verify_chain`.
class InstallationLicenseEvent < ApplicationRecord
  GENESIS = ('0' * 64).freeze

  before_update { raise ActiveRecord::ReadOnlyRecord }
  before_destroy { raise ActiveRecord::ReadOnlyRecord }

  def self.record!(event_type, license_id: nil, data: {})
    transaction do
      connection.execute('SELECT pg_advisory_xact_lock(7461190)')
      prev = order(:id).last&.event_hash || GENESIS
      created_at = Time.current.change(usec: Time.current.usec)
      event = new(event_type: event_type.to_s, license_id: license_id, data: data.as_json,
                  prev_hash: prev, created_at: created_at)
      event.event_hash = compute_hash(event)
      event.save!
      event
    end
  end

  def self.compute_hash(event)
    material = [event.prev_hash, event.event_type, event.license_id.to_s, canonical(event.data), event.created_at.utc.iso8601(6)].join('|')
    Digest::SHA256.hexdigest(material)
  end

  def self.canonical(value)
    JSON.generate(deep_sort(value))
  end

  def self.deep_sort(value)
    case value
    when Hash then value.sort_by { |k, _| k.to_s }.to_h { |k, v| [k.to_s, deep_sort(v)] }
    when Array then value.map { |v| deep_sort(v) }
    else value
    end
  end

  # Returns the id of the first broken row, or nil when the chain is intact.
  def self.verify_chain
    prev = GENESIS
    order(:id).find_each do |event|
      return event.id unless event.prev_hash == prev && event.event_hash == compute_hash(event)

      prev = event.event_hash
    end
    nil
  end
end
