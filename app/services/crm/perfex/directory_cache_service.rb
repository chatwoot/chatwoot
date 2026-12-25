## Caches a trimmed copy of one account's CRM contact directory in Redis. The key carries the
## account id: each account talks to its own CRM, so directories must never be shared.
class Crm::Perfex::DirectoryCacheService
  CACHE_KEY = 'crm:perfex:directory:v2:%<account_id>s'.freeze
  TTL = 24.hours
  CACHED_FIELDS = %w[id userid firstname lastname email phonenumber].freeze

  def self.cache_key(account_id)
    format(self::CACHE_KEY, account_id: account_id)
  end

  def initialize(client = nil, account_id:)
    @client = client
    @account_id = account_id
  end

  # Read-only cache access; never crawls the CRM. Returns nil when cold.
  def peek
    read_cache
  end

  def fetch_all
    cached = read_cache
    return cached if cached

    records = fetch_source
    write_cache(records)
    records
  end

  def refresh!
    write_cache(fetch_source)
  end

  def clear!
    Redis::Alfred.delete(cache_key)
  end

  private

  def cache_key
    self.class.cache_key(@account_id)
  end

  def fetch_source
    @client.fetch_all_contacts
  end

  def read_cache
    raw = Redis::Alfred.get(cache_key)
    JSON.parse(raw) if raw.present?
  end

  def write_cache(records)
    payload = records.map { |record| record.slice(*self.class::CACHED_FIELDS) }
    Redis::Alfred.setex(cache_key, payload.to_json, TTL)
  end
end
