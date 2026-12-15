class YearInReviews::BuildAccountJob < ApplicationJob
  queue_as :low

  def perform(account, year)
    key = YearInReviewBuilder.ui_settings_key(account.id, year)

    account.users.find_each do |user|
      data = YearInReviewBuilder.new(account: account, user: user, year: year).build
      # Lock so a profile save landing mid-write cannot drop the review or the user's other settings.
      user.with_lock do
        user.update!(ui_settings: (user.ui_settings || {}).merge(key => data))
      end
    end
  end
end
