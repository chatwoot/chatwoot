# Tags New Relic transactions with who is acting: user_id and user_type (the
# signed-in User, or the AgentBot behind an API token) and account_id. Current
# (lib/current.rb) is where the app records both, for dashboard sessions, API
# tokens and the jobs that run as a user, so hooking its writers covers all of
# them without touching a controller. Only ids and the user's class are sent: no email or name.
if defined?(NewRelic::Agent)
  module NewRelicUserAttributes
    def user=(user)
      super
      NewRelicUserAttributes.add { { user_id: user.id, user_type: user.class.name } } if user
    end

    def account=(account)
      super
      NewRelicUserAttributes.add { { account_id: account.id } } if account
    end

    # Telemetry must never fail a request or a job.
    def self.add
      NewRelic::Agent.add_custom_attributes(yield)
    rescue StandardError => e
      Rails.logger.warn("NewRelicUserAttributes: #{e.class}: #{e.message}")
    end
  end

  Rails.application.config.to_prepare { Current.singleton_class.prepend(NewRelicUserAttributes) }
end
