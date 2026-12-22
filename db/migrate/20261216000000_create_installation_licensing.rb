class CreateInstallationLicensing < ActiveRecord::Migration[7.2]
  def change # rubocop:disable Metrics/MethodLength
    # Single-row table: identity and license of this on-prem installation.
    create_table :installation_states do |t|
      t.string :installation_id, null: false
      t.text :license_token
      t.string :license_id
      t.datetime :license_issued_at
      t.datetime :high_water_at
      t.datetime :rollback_detected_at
      t.datetime :last_heartbeat_at
      t.string :last_heartbeat_status
      t.timestamps
    end
    add_index :installation_states, :installation_id, unique: true

    # Append-only, hash-chained audit log of every license change.
    create_table :installation_license_events do |t|
      t.string :event_type, null: false
      t.string :license_id
      t.jsonb :data, null: false, default: {}
      t.string :prev_hash, null: false
      t.string :event_hash, null: false
      t.datetime :created_at, null: false
    end
    add_index :installation_license_events, :event_hash, unique: true

    # Installation-wide metered usage (monthly), independent of per-account licenses.
    create_table :installation_usage_counters do |t|
      t.string :metric, null: false
      t.date :period_start, null: false
      t.bigint :used, null: false, default: 0
      t.timestamps
    end
    add_index :installation_usage_counters, [:metric, :period_start], unique: true, name: 'index_installation_usage_on_metric_period'
  end
end
