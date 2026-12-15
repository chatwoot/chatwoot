class YearInReviews::BuildAccountJob < ApplicationJob
  queue_as :low

  def perform(account, year)
    account.users.find_each do |user|
      YearInReviews::BuildUserJob.perform_later(account, user, year)
    end
  end
end
