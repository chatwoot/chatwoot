# frozen_string_literal: true

FactoryBot.define do
  factory :account do
    sequence(:name) { |n| "Account #{n}" }
    status { 'active' }
    domain { 'test.com' }
    sequence(:subdomain) { |n| "account-#{n}.test.local" }
    support_email { 'support@test.com' }
  end
end
