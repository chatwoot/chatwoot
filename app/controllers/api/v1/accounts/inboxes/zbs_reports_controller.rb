# Monthly ZBS usage for one Zalo OA inbox, per template: message counts by status and the estimated
# cost, i.e. messages Zalo accepted (they carry a Zalo msg_id) times the template price at send time.
class Api::V1::Accounts::Inboxes::ZbsReportsController < Api::V1::Accounts::BaseController
  # content_attributes is a json column holding a JSON-encoded string (Message serializes it with
  # `store ..., coder: JSON`), so it is unwrapped before reading the zbs key.
  ZBS_ATTRIBUTES = "(messages.content_attributes #>> '{}')::jsonb -> 'zbs'".freeze

  before_action :check_admin_authorization?
  before_action :fetch_inbox

  def show
    # Months follow Vietnam time, as Zalo bills.
    zone = Time.find_zone(ZaloOa::Zbs::SendingWindow::TIME_ZONE)
    month = params[:month].present? ? Date.strptime(params[:month], '%Y-%m') : zone.today
    range = zone.local(month.year, month.month).all_month
    rows = @inbox.messages.outgoing.where(created_at: range).where("#{ZBS_ATTRIBUTES} IS NOT NULL")
                 .pluck(Arel.sql(ZBS_ATTRIBUTES), :status, :source_id)
    render json: { month: month.strftime('%Y-%m'), templates: summarize(rows) }
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::ZaloOa').find(params[:inbox_id])
  end

  def summarize(rows)
    rows.group_by { |zbs, _status, _source_id| zbs['template_id'] }.map do |template_id, template_rows|
      statuses = template_rows.map(&:second).tally
      accepted = template_rows.select(&:third)
      {
        template_id: template_id,
        template_name: template_rows.last.first['template_name'],
        total: template_rows.size,
        sent: statuses['sent'].to_i,
        delivered: statuses['delivered'].to_i + statuses['read'].to_i,
        failed: statuses['failed'].to_i,
        estimated_cost: accepted.sum { |zbs, _status, _source_id| zbs['price'].to_i }
      }
    end
  end
end
