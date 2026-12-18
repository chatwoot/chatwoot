module InstagramCommentsHelper
  # Enables ENABLE_INSTAGRAM_CHANNEL_COMMENTS for the block. GlobalConfig caches values in
  # Redis, so the cache is cleared on both sides to avoid leaking the flag between examples.
  def with_instagram_comments_enabled(&)
    GlobalConfig.clear_cache
    with_modified_env(ENABLE_INSTAGRAM_CHANNEL_COMMENTS: 'true', &)
  ensure
    GlobalConfig.clear_cache
  end
end

RSpec.configure do |config|
  config.include InstagramCommentsHelper
end
