# == Schema Information
#
# Table name: year_in_reviews
#
#  id              :bigint           not null, primary key
#  data            :jsonb            not null
#  year            :integer          not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_user_id :bigint           not null
#
# Indexes
#
#  index_year_in_reviews_on_account_user_id_and_year  (account_user_id,year) UNIQUE
#
# A member's Wrapped for one year, built ahead of time by
# YearInReviews::BuildAccountJob and served as is.
class YearInReview < ApplicationRecord
  CURRENT_YEAR = 2026

  belongs_to :account_user

  validates :year, presence: true
  validates :year, uniqueness: { scope: :account_user_id }
end
