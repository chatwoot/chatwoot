module SafeMailServer::Connection
  private

  def tcp_socket(host, port)
    super(SafeMailServer.resolve(host), port)
  end
end
