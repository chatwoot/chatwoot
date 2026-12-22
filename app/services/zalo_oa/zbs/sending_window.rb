# Zalo rejects ZBS template sends at night with error -133; the current docs give the closed
# period as 22:00-07:00 Vietnam time.
module ZaloOa::Zbs::SendingWindow
  TIME_ZONE = 'Asia/Ho_Chi_Minh'.freeze
  OPEN_HOUR = 7
  CLOSE_HOUR = 22

  def self.open?(time = Time.current)
    (OPEN_HOUR...CLOSE_HOUR).cover?(time.in_time_zone(TIME_ZONE).hour)
  end
end
