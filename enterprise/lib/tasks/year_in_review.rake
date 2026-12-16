accounts_to_build = lambda do |from_account_id|
  puts from_account_id ? "Finding paid accounts from account #{from_account_id}..." : 'Finding paid accounts...'
  free_plan = InstallationConfig.find_by!(name: 'CHATWOOT_CLOUD_PLANS').value.first.fetch('name')
  accounts = from_account_id ? Account.active.where(id: Integer(from_account_id)..) : Account.active
  paid_accounts = accounts.find_each.select do |account|
    plan_name = account.custom_attributes['plan_name']
    account.billing_provider == 'shopify' ? plan_name.present? : plan_name.present? && plan_name != free_plan
  end
  puts "Found #{paid_accounts.size} paid accounts"
  paid_accounts
end

review_account_id = lambda do |key, year|
  account_id = key[/\Ayear_in_review_(\d+)_#{year}\z/, 1]
  account_id&.to_i
end

namespace :year_in_review do
  desc 'Build Wrapped for every member of the paid accounts, replacing any earlier build. Pass an account ID to resume ' \
       "from it, skipping lower IDs. Usage: rake 'year_in_review:build[2026]' or rake 'year_in_review:build[2026,ACCOUNT_ID]'"
  task :build, [:year, :from_account_id] => :environment do |_task, args|
    year = Integer(args[:year])
    $stdout.sync = true
    ActiveRecord::Base.connection.execute("SET statement_timeout = '600s'")
    started_at = Time.current

    paid_accounts = accounts_to_build.call(args[:from_account_id])

    built = 0
    failures = []
    paid_accounts.each.with_index(1) do |account, account_index|
      key = "year_in_review_#{account.id}_#{year}"
      members = account.users.count
      puts "[#{account_index}/#{paid_accounts.size}] account #{account.id}: #{members} members"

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
  desc 'Print the count, low, percentiles, median, mean and high of each Wrapped metric across the paid accounts. ' \
       "Usage: rake 'year_in_review:stats[2026]'"
  task :stats, [:year] => :environment do |_task, args|
    year = Integer(args[:year])
    ActiveRecord::Base.connection.execute("SET statement_timeout = '600s'")
    paid_account_ids = accounts_to_build.call(nil).to_set(&:id)

    reviews = []
    User.find_each do |user|
      (user.ui_settings || {}).each do |key, review|
        reviews << review if paid_account_ids.include?(review_account_id.call(key, year)) && review.is_a?(Hash)
      end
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

namespace :year_in_review do
  desc "Remove Wrapped reviews whose account isn't paid, so their members don't see Wrapped. Usage: rake 'year_in_review:clean[2026]'"
  task :clean, [:year] => :environment do |_task, args|
    year = Integer(args[:year])
    $stdout.sync = true
    paid_account_ids = accounts_to_build.call(nil).to_set(&:id)

    removed = 0
    User.find_each do |user|
      stale_keys = (user.ui_settings || {}).keys.select do |key|
        account_id = review_account_id.call(key, year)
        account_id && paid_account_ids.exclude?(account_id)
      end
      next if stale_keys.empty?

      user.with_lock { user.update!(ui_settings: user.ui_settings.except(*stale_keys)) }
      removed += stale_keys.size
    end

    puts "Removed #{removed} reviews for #{year} from accounts that aren't paid"
  end
end
