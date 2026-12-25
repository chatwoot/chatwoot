class Api::V1::Accounts::Conversations::CrmTicketsController < Api::V1::Accounts::Conversations::BaseController
  include CrmTicketsFeatureConcern

  def index
    entries = Crm::Perfex::ConversationTickets.entries(@conversation.custom_attributes)
    config = Crm::Perfex::Config.for(Current.account)
    return render json: { payload: [] } if entries.empty? || !config.configured?

    render json: { payload: fetch_tickets(config.ticket_client, entries) }
  end

  private

  def fetch_tickets(client, entries)
    # A ticket deleted in the CRM must not blank out the rest of the panel.
    entries.reverse.filter_map { |entry| fetch_one(client, entry) }
  end

  def fetch_one(client, entry)
    ticket = client.fetch_ticket(entry['ticket_id'])
    return if ticket.blank?

    ticket.slice('ticketid', 'subject', 'status', 'priority', 'department', 'date', 'lastreply')
          .merge('sent_at' => entry['sent_at'])
  rescue Crm::Perfex::Api::BaseClient::ApiError => e
    Rails.logger.warn "Crm::Perfex ticket #{entry['ticket_id']} unavailable: #{e.message}"
    nil
  end
end
