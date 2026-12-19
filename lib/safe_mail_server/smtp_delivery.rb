module SafeMailServer::SmtpDelivery
  private

  def build_smtp_session
    super.extend(SafeMailServer::Connection)
  end
end
