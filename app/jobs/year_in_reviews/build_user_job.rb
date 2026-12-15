class YearInReviews::BuildUserJob < ApplicationJob
  queue_as :low

  def perform(account, user, year)
    key = "year_in_review_#{account.id}_#{year}"
    data = YearInReviewBuilder.new(account: account, user: user, year: year).build

    user.with_lock do
      user.update!(ui_settings: (user.ui_settings || {}).merge(key => data))
    end
  end
end
