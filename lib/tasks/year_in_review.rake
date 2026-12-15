namespace :year_in_review do
  desc 'Build every user\'s Wrapped ahead of time, one job per account. Usage: rake year_in_review:build[2026]'
  task :build, [:year] => :environment do |_task, args|
    year = Integer(args[:year] || YearInReviewBuilder::CURRENT_YEAR)

    Account.find_each do |account|
      YearInReviews::BuildAccountJob.perform_later(account, year)
    end
  end
end
