require 'rails_helper'

RSpec.describe ApplicationRecord do
  describe '.advisory_transaction_lock' do
    def lock_queries(...)
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { Contact.advisory_transaction_lock(...) }
      queries
    end

    it 'locks a number as it is' do
      expect(lock_queries(-2, 42)).to include('SELECT pg_advisory_xact_lock(-2, 42)')
    end

    it 'hashes a text key into a 32-bit number' do
      key = Digest::SHA256.digest('user-42').unpack1('l>')

      expect(lock_queries(-2, 'user-42')).to include("SELECT pg_advisory_xact_lock(-2, #{key})")
    end
  end
end
