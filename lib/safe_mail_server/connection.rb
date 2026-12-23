module SafeMailServer::Connection
  private

  def tcp_socket(host, port)
    *fallbacks, last = SafeMailServer.resolve(host)

    fallbacks.each do |address|
      return super(address, port)
    rescue SystemCallError, Net::OpenTimeout
      next
    end

    super(last, port)
  end
end
