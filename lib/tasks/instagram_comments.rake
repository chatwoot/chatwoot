namespace :instagram do
  desc 'Subscribe existing Instagram channels to the comments webhook field and report the ones that need reconnection'
  task resubscribe_comments: :environment do
    subscribed = []
    needs_reconnection = []

    Channel::Instagram.includes(:inbox).find_each do |channel|
      next if channel.inbox.blank? || channel.reauthorization_required?

      channel.subscribe_comments!
      subscribed << channel.id
    rescue Instagram::ConnectionError, Instagram::UnifiedLoginService::Error => e
      # Tokens granted before comment management was requested cannot subscribe to
      # `comments`. Keep direct messages working and ask for the inbox to be reconnected,
      # which grants the permission and resubscribes automatically.
      channel.subscribe
      needs_reconnection << channel.id
      Rails.logger.warn("Instagram channel ##{channel.id} cannot receive comments until it is reconnected: #{e.message}")
    end

    puts "Subscribed to comments: #{subscribed.size} channel(s)."
    puts "Need reconnection to receive comments: #{needs_reconnection.size} channel(s)#{": #{needs_reconnection.join(', ')}" if needs_reconnection.any?}."
  end
end
