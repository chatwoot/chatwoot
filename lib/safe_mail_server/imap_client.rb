require 'net/imap'

class SafeMailServer::ImapClient < Net::IMAP
  include SafeMailServer::Connection
end
