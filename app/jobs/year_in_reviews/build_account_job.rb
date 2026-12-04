class YearInReviews::BuildAccountJob < ApplicationJob
  queue_as :low

  def perform(account, year)
    account.account_users.includes(:user).find_each do |account_user|
      review = account_user.year_in_reviews.find_or_initialize_by(year: year)
      review.update!(data: YearInReviewBuilder.new(account: account, user: account_user.user, year: year).build)
    end
  end
end
