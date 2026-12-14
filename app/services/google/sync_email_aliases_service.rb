# Stores the Gmail "Send mail as" addresses of a Google inbox, so replies can go out from the alias a customer wrote to.
# Gmail only keeps a custom From address when it is an accepted send-as address of the account; it rewrites any other.
# Only addresses marked "Treat as an alias" are stored: that flag says mail to the address arrives in this mailbox,
# so the customer's next reply to it still reaches the inbox.
# Refer: https://developers.google.com/gmail/api/reference/rest/v1/users.settings.sendAs/list
class Google::SyncEmailAliasesService
  SEND_AS_URL = 'https://gmail.googleapis.com/gmail/v1/users/me/settings/sendAs'.freeze

  class SyncFailed < StandardError; end

  pattr_initialize [:channel!]

  def perform
    response = request_send_as_addresses
    raise SyncFailed, "Gmail sendAs request failed for channel #{channel.id}: #{response.code} #{response.body}" unless response.success?

    channel.update!(aliases: accepted_aliases(response.parsed_response['sendAs']), aliases_synced_at: Time.current)
  end

  private

  def request_send_as_addresses
    HTTParty.get(SEND_AS_URL, headers: { 'Authorization' => "Bearer #{access_token}" }, timeout: 15)
  rescue OAuth2::Error, Net::OpenTimeout, Net::ReadTimeout => e
    raise SyncFailed, "Gmail sendAs request failed for channel #{channel.id}: #{e.class} #{e.message}"
  end

  def access_token
    Google::RefreshOauthTokenService.new(channel: channel).access_token
  end

  def accepted_aliases(send_as_entries)
    accepted_entries = Array.wrap(send_as_entries).select do |entry|
      entry['verificationStatus'] == 'accepted' && entry['treatAsAlias'] && !entry['isPrimary']
    end
    addresses = accepted_entries.map { |entry| entry['sendAsEmail'].downcase }
    addresses.uniq - [channel.email.downcase]
  end
end
