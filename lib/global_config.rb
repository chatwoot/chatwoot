class GlobalConfig
  VERSION = 'V1'.freeze
  KEY_PREFIX = 'GLOBAL_CONFIG'.freeze
  DEFAULT_EXPIRY = 1.day

  class << self
    def get(*args)
      config_keys = *args
      config = {}

      config_keys.each do |config_key|
        config[config_key] = load_from_cache(config_key)
      end

      typecast_config(config)
      config.with_indifferent_access
    end

    def get_value(arg)
      load_from_cache(arg)
    end

    def invalidate_cache(*config_keys)
      $alfred.with { |conn| conn.del(*config_keys.map { |config_key| cache_key(config_key) }) }
    end

    def clear_cache
      $alfred.with do |conn|
        cached_keys = conn.scan_each(match: cache_key('*'), count: 1000).to_a
        conn.del(*cached_keys) if cached_keys.any?
      end
    end

    private

    def typecast_config(config)
      general_configs = ConfigLoader.new.general_configs
      config.each do |config_key, config_value|
        config_type = general_configs.find { |c| c['name'] == config_key }&.dig('type')
        config[config_key] = ActiveRecord::Type::Boolean.new.cast(config_value) if config_type == 'boolean'
      end
    end

    def cache_key(config_key)
      "#{VERSION}:#{KEY_PREFIX}:#{config_key}"
    end

    def load_from_cache(config_key)
      key = cache_key(config_key)
      cached_value = $alfred.with { |conn| conn.get(key) }

      if cached_value.blank?
        value_from_db = db_fallback(config_key)
        cached_value = { value: value_from_db }.to_json
        $alfred.with { |conn| conn.set(key, cached_value, { ex: DEFAULT_EXPIRY }) }
      end

      JSON.parse(cached_value)['value']
    end

    def db_fallback(config_key)
      InstallationConfig.find_by(name: config_key)&.value
    end
  end
end
