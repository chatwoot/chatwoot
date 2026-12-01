# == Schema Information
#
# Table name: notification_subscriptions
#
#  id                      :bigint           not null, primary key
#  identifier              :text
#  subscription_attributes :jsonb            not null
#  subscription_type       :integer          not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  user_id                 :bigint           not null
#
# Indexes
#
#  index_notification_subscriptions_on_identifier  (identifier) UNIQUE
#  index_notification_subscriptions_on_user_id     (user_id)
#

class NotificationSubscription < ApplicationRecord
  belongs_to :user
  validates :identifier, presence: true
  validate :browser_push_endpoint_supported, if: :browser_push?

  SUBSCRIPTION_TYPES = {
    browser_push: 1,
    fcm: 2,
    apns_voip: 3
  }.freeze

  BROWSER_PUSH_HOSTS = %w[fcm.googleapis.com jmt17.google.com].freeze
  BROWSER_PUSH_HOST_SUFFIXES = %w[.push.services.mozilla.com .notify.windows.com .push.apple.com].freeze

  enum :subscription_type, SUBSCRIPTION_TYPES

  def supported_browser_push_endpoint?
    endpoint = subscription_attributes['endpoint'] if subscription_attributes.is_a?(Hash)
    uri = URI.parse(endpoint.to_s)
    host = uri.host.to_s.downcase
    uri.is_a?(URI::HTTPS) && (BROWSER_PUSH_HOSTS.include?(host) || host.end_with?(*BROWSER_PUSH_HOST_SUFFIXES))
  rescue URI::InvalidURIError
    false
  end

  private

  def browser_push_endpoint_supported
    errors.add(:subscription_attributes, 'endpoint is not a supported push service') unless supported_browser_push_endpoint?
  end
end
