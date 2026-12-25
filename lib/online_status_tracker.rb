class OnlineStatusTracker
  # NOTE: You can customise the environment variable to keep your agents/contacts as online for longer
  PRESENCE_DURATION = ENV.fetch('PRESENCE_DURATION', 20).to_i.seconds
  # Widget pings every 60s, so contacts need a longer presence window
  CONTACT_PRESENCE_DURATION = ENV.fetch('CONTACT_PRESENCE_DURATION', 90).to_i.seconds

  # What get_presence and get_status return, read for many contacts and users at once
  Presence = Data.define(:online, :status)

  # presence : sorted set with timestamp as the score & object id as value

  # obj_type: Contact | User
  def self.update_presence(account_id, obj_type, obj_id)
    ::Redis::Alfred.zadd(presence_key(account_id, obj_type), Time.now.to_i, obj_id)
  end

  def self.get_presence(account_id, obj_type, obj_id)
    connected_time = ::Redis::Alfred.zscore(presence_key(account_id, obj_type), obj_id)
    recently_connected?(connected_time, obj_type)
  end

  # Reads the presence of contacts and users, and the status of the users, in one round trip.
  # Returns a Presence for each id, under :contacts and :users.
  def self.load_presences(account_id, contact_ids:, user_ids:)
    replies = ::Redis::Alfred.pipelined do |pipeline|
      contact_ids.each { |contact_id| pipeline.zscore(presence_key(account_id, 'Contact'), contact_id) }
      user_ids.each do |user_id|
        pipeline.zscore(presence_key(account_id, 'User'), user_id)
        pipeline.hget(status_key(account_id), user_id)
      end
    end
    contact_replies = replies.first(contact_ids.size)
    user_replies = replies.drop(contact_ids.size).each_slice(2)

    {
      contacts: contact_ids.zip(contact_replies).to_h { |id, time| [id, Presence.new(online: recently_connected?(time, 'Contact'), status: nil)] },
      users: user_ids.zip(user_replies).to_h { |id, (time, status)| [id, Presence.new(online: recently_connected?(time, 'User'), status: status)] }
    }
  end

  def self.recently_connected?(connected_time, obj_type)
    duration = obj_type == 'Contact' ? CONTACT_PRESENCE_DURATION : PRESENCE_DURATION
    connected_time.present? && connected_time > (Time.zone.now - duration).to_i
  end
  private_class_method :recently_connected?

  def self.presence_key(account_id, type)
    case type
    when 'Contact'
      format(::Redis::Alfred::ONLINE_PRESENCE_CONTACTS, account_id: account_id)
    else
      format(::Redis::Alfred::ONLINE_PRESENCE_USERS, account_id: account_id)
    end
  end

  # online status : online | busy | offline
  # redis hash with obj_id key && status as value

  def self.set_status(account_id, user_id, status)
    ::Redis::Alfred.hset(status_key(account_id), user_id, status)
  end

  def self.get_status(account_id, user_id)
    ::Redis::Alfred.hget(status_key(account_id), user_id)
  end

  def self.status_key(account_id)
    format(::Redis::Alfred::ONLINE_STATUS, account_id: account_id)
  end

  def self.get_available_contact_ids(account_id)
    range_start = (Time.zone.now - CONTACT_PRESENCE_DURATION).to_i
    # exclusive minimum score is specified by prefixing (
    # we are clearing old records because this could clogg up the sorted set
    ::Redis::Alfred.zremrangebyscore(presence_key(account_id, 'Contact'), '-inf', "(#{range_start}")
    ::Redis::Alfred.zrangebyscore(presence_key(account_id, 'Contact'), range_start, '+inf')
  end

  def self.get_available_contacts(account_id)
    # returns {id1: 'online', id2: 'online'}
    get_available_contact_ids(account_id).index_with { |_id| 'online' }
  end

  def self.get_available_users(account_id)
    user_ids = get_available_user_ids(account_id)

    return {} if user_ids.blank?

    user_availabilities = ::Redis::Alfred.hmget(status_key(account_id), user_ids)
    user_ids.map.with_index { |id, index| [id, (user_availabilities[index] || get_availability_from_db(account_id, id))] }.to_h
  end

  def self.get_availability_from_db(account_id, user_id)
    availability = AccountUser.find_by(account_id: account_id, user_id: user_id).availability
    set_status(account_id, user_id, availability)
    availability
  end

  def self.get_available_user_ids(account_id)
    range_start = (Time.zone.now - PRESENCE_DURATION).to_i
    user_ids = ::Redis::Alfred.zrangebyscore(presence_key(account_id, 'User'), range_start, '+inf')
    # since we are dealing with redis items as string, casting to string
    user_ids += AccountUser.where(account_id: account_id, auto_offline: false).pluck(:user_id).map(&:to_s)
    user_ids.uniq
  end
end
