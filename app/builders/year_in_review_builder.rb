class YearInReviewBuilder
  TIME_ZONE = 'UTC'.freeze

  attr_reader :account, :user, :year

  def initialize(account:, user:, year:)
    @account = account
    @user = user
    @year = year
  end

  def build
    {
      year: year,
      total_conversations: assigned_conversations.count,
      replies_sent: skip_on_timeout { replies.count },
      private_notes_sent: skip_on_timeout { private_notes.count },
      resolved_conversations: skip_on_timeout { resolved_events.count },
      busiest_day: busiest_day,
      busiest_hour: skip_on_timeout { busiest_hour },
      avg_first_response_seconds: skip_on_timeout { average_first_response_seconds },
      csat: csat_summary
    }
  end

  private

  def skip_on_timeout
    yield
  rescue ActiveRecord::QueryCanceled
    nil
  end

  def year_range
    @year_range ||= Time.utc(year).all_year
  end

  def assigned_conversations
    account.conversations.where(assignee_id: user.id, created_at: year_range)
  end

  def replies
    account.messages.where(sender: user, message_type: :outgoing, private: false, created_at: year_range)
  end

  def private_notes
    account.messages.where(sender: user, private: true, created_at: year_range)
  end

  def resolved_events
    account.reporting_events.where(name: 'conversation_resolved', user_id: user.id, created_at: year_range)
  end

  def busiest_day
    date, count = assigned_conversations.group_by_day(:created_at, time_zone: TIME_ZONE).count.max_by { |_date, total| total }
    return if date.nil?

    { date: date.iso8601, count: count }
  end

  def busiest_hour
    hour, count = replies.reorder(nil).group_by_hour_of_day(:created_at, time_zone: TIME_ZONE).count.max_by { |_hour, total| total }
    hour if count.positive?
  end

  def average_first_response_seconds
    account.reporting_events
           .where(name: 'first_response', user_id: user.id, created_at: year_range)
           .average(:value_in_business_hours)
           &.round
  end

  def csat_summary
    responses = account.csat_survey_responses.where(assigned_agent_id: user.id, created_at: year_range)
    total = responses.count
    return if total.zero?

    {
      total: total,
      average_rating: responses.average(:rating).to_f.round(1),
      five_star_count: responses.where(rating: 5).count
    }
  end
end
