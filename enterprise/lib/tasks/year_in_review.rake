paid_accounts = lambda do |accounts|
  free_plan = InstallationConfig.find_by!(name: 'CHATWOOT_CLOUD_PLANS').value.first.fetch('name')
  accounts.find_each.select do |account|
    plan_name = account.custom_attributes['plan_name']
    account.billing_provider == 'shopify' ? plan_name.present? : plan_name.present? && plan_name != free_plan
  end
end

accounts_to_build = lambda do |from_account_id|
  cloud = ENV['DEPLOYMENT_ENV'] == 'cloud'
  scope = cloud ? 'paid accounts' : 'accounts'
  puts from_account_id ? "Finding #{scope} from account #{from_account_id}..." : "Finding #{scope}..."
  accounts = from_account_id ? Account.active.where(id: Integer(from_account_id)..) : Account.active
  accounts = cloud ? paid_accounts.call(accounts) : accounts.to_a
  puts "Found #{accounts.size} #{scope}"
  accounts
end

namespace :year_in_review do
  desc 'Build Wrapped for every member of the active accounts, replacing any earlier build. Set DEPLOYMENT_ENV=cloud to build only ' \
       'paid accounts. Pass an account ID to resume from it, skipping lower IDs. ' \
       "Usage: rake 'year_in_review:build[2026]' or DEPLOYMENT_ENV=cloud rake 'year_in_review:build[2026,ACCOUNT_ID]'"
  task :build, [:year, :from_account_id] => :environment do |_task, args|
    year = Integer(args[:year])
    $stdout.sync = true
    ActiveRecord::Base.connection.execute("SET statement_timeout = '600s'")
    started_at = Time.current

    accounts = accounts_to_build.call(args[:from_account_id])

    built = 0
    failures = []
    accounts.each.with_index(1) do |account, account_index|
      key = "year_in_review_#{account.id}_#{year}"
      members = account.users.count
      puts "[#{account_index}/#{accounts.size}] account #{account.id}: #{members} members"

      account.users.find_each.with_index(1) do |user, member_index|
        member_started_at = Time.current
        print "  [#{member_index}/#{members}] user #{user.id}... "
        data = YearInReviewBuilder.new(account: account, user: user, year: year).build
        user.with_lock { user.update!(ui_settings: (user.ui_settings || {}).merge(key => data)) }
        built += 1
        puts "done in #{(Time.current - member_started_at).round(1)}s"
      rescue StandardError => e
        failures << { account_id: account.id, user_id: user.id, error: e.class.name }
        puts "failed after #{(Time.current - member_started_at).round(1)}s (#{e.class.name})"
      end
    end

    puts "Finished in #{((Time.current - started_at) / 60).round(1)} minutes: built #{built} members, #{failures.size} failed"
    pp failures if failures.any?
  end
end

namespace :year_in_review do
  desc "Print the count, low, percentiles, median, mean and high of each Wrapped metric. Usage: rake 'year_in_review:stats[2026]'"
  task :stats, [:year] => :environment do |_task, args|
    review_key = /\Ayear_in_review_\d+_#{Integer(args[:year])}\z/
    ActiveRecord::Base.connection.execute("SET statement_timeout = '600s'")

    reviews = []
    User.find_each do |user|
      (user.ui_settings || {}).each { |key, review| reviews << review if key.match?(review_key) && review.is_a?(Hash) }
    end
    puts "#{reviews.size} reviews for #{args[:year]}"
    percentile_ranks = [10, 25, 50, 75, 90, 99]

    %w[total_conversations replies_sent private_notes_sent resolved_conversations busiest_day.count busiest_hour
       avg_first_response_seconds csat.total csat.average_rating csat.five_star_count].each do |metric|
      values = reviews.filter_map { |review| review.dig(*metric.split('.'))&.to_f }.sort
      next puts("#{metric}: no data") if values.empty?

      percentiles = percentile_ranks.map { |rank| "p#{rank} #{values[(rank / 100.0 * (values.size - 1)).round]}" }
      median = (values[(values.size - 1) / 2] + values[values.size / 2]) / 2
      puts "#{metric}: count #{values.size}, low #{values.first}, #{percentiles.join(', ')}, " \
           "median #{median}, mean #{(values.sum / values.size).round(1)}, high #{values.last}"
    end
  end
end
