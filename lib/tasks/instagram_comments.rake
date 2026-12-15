namespace :instagram do
  desc 'Subscribe existing Instagram channels to the comments webhook field and report the ones that need reconnection'
  task resubscribe_comments: :environment do
    abort 'Enable ENABLE_INSTAGRAM_CHANNEL_COMMENTS in Super Admin before running this task.' unless Channel::Instagram.comments_enabled?

    results = Hash.new { |hash, key| hash[key] = [] }
    restore_messaging_subscription = lambda do |channel|
      channel.subscribe!
      true
    rescue StandardError => e
      Rails.logger.error("Instagram channel ##{channel.id} messaging subscription failed: #{e.class}")
      false
    end

    Channel::Instagram.includes(:inbox).find_each do |channel|
      next if channel.inbox.blank? || channel.reauthorization_required?

      channel.subscribe_comments!
      results[:subscribed] << channel.id
    rescue StandardError => e
      # Tokens granted before comment management was requested cannot subscribe to
      # `comments`. Reconnecting the inbox grants the permission and resubscribes.
      Rails.logger.warn("Instagram channel ##{channel.id} cannot receive comments until it is reconnected: #{e.class}")
      results[:needs_reconnection] << channel.id
      results[:messaging_unconfirmed] << channel.id unless restore_messaging_subscription.call(channel)
    end

    puts "Subscribed to comments: #{results[:subscribed].size} channel(s)."
    puts "Need reconnection to receive comments: #{results[:needs_reconnection].size} channel(s) #{results[:needs_reconnection].inspect}."
    puts "Messaging subscription could not be confirmed: #{results[:messaging_unconfirmed].inspect}." if results[:messaging_unconfirmed].any?
  end
end
