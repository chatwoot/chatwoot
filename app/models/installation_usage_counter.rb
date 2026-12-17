# == Schema Information
#
# Table name: installation_usage_counters
#
#  id           :bigint           not null, primary key
#  metric       :string           not null
#  period_start :date             not null
#  used         :bigint           default(0), not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#
# Indexes
#
#  index_installation_usage_on_metric_period  (metric,period_start) UNIQUE
#
class InstallationUsageCounter < ApplicationRecord
  def self.add!(metric:, period_start:, amount: 1)
    now = Time.current
    sql = sanitize_sql_array([<<~SQL.squish, metric.to_s, period_start, amount.to_i, now, now])
      INSERT INTO installation_usage_counters (metric, period_start, used, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT (metric, period_start)
      DO UPDATE SET used = installation_usage_counters.used + EXCLUDED.used, updated_at = EXCLUDED.updated_at
    SQL
    connection.execute(sql)
  end

  def self.used(metric:, period_start:)
    where(metric: metric.to_s, period_start: period_start).sum(:used)
  end
end
