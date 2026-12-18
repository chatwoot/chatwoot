require 'net/imap'

class Imap::BaseFetchEmailService
  MAX_MESSAGES_PER_SYNC = 500
  # The header pass reads only the Message-ID for dedupe and the sender fields that
  # MailPresenter#notification_email_from_chatwoot? checks. Full headers also carry Received,
  # DKIM and ARC blocks, which cost bandwidth and parse time on every sync.
  HEADER_FIELDS = %w[MESSAGE-ID FROM REPLY-TO X-ORIGINAL-SENDER].freeze
  HEADER_FETCH_ATTR = "BODY.PEEK[HEADER.FIELDS (#{HEADER_FIELDS.join(' ')})]".freeze
  # Servers echo the section back in their own spelling and case, so match the response key by prefix.
  HEADER_RESPONSE_PREFIX = 'BODY[HEADER'.freeze
  FULL_HEADER_FETCH_ATTR = 'BODY.PEEK[HEADER]'.freeze

  pattr_initialize [:channel!, :interval]

  def fetch_emails
    # Override this method
  end

  # Yields each new email as soon as its body is fetched. The caller saves it before the next body is
  # downloaded, so a sync holds one email in memory instead of up to MAX_MESSAGES_PER_SYNC.
  # The connection is closed even when a fetch raises, so a failed sync does not leave a socket and
  # net-imap's reader thread open in the worker.
  def perform(&)
    fetch_emails(&)
  ensure
    terminate_imap_connection if @imap_client
  end

  private

  def authentication_type
    # Override this method
  end

  def imap_password
    # Override this method
  end

  def imap_client
    @imap_client ||= build_imap_client
  end

  def mail_info_logger(inbound_mail, seq_no)
    return if Rails.env.test?

    Rails.logger.info("
      #{channel.provider} Email id: #{inbound_mail.from} - message_source_id: #{inbound_mail.message_id} - sequence id: #{seq_no}")
  end

  def email_already_present?(message_id)
    already_present_message_ids([message_id]).include?(message_id)
  end

  # Checks a whole header batch with one query and one Redis round trip, instead of one of each per email.
  # unscope(:order) drops Message's default_scope ORDER BY, which would full-scan large inboxes.
  def already_present_message_ids(message_ids)
    saved = channel.inbox.messages.unscope(:order).where(source_id: message_ids).distinct.pluck(:source_id)
    saved.to_set | deleted_message_tracker.deleted_ids(message_ids - saved)
  end

  def deleted_message_tracker
    @deleted_message_tracker ||= Imap::DeletedMessageTracker.new(inbox: channel.inbox)
  end

  def fetch_mail_for_channel
    fetch_message_ids_with_sequence.each do |message_id_with_seq|
      inbound_mail = process_message_id(message_id_with_seq)
      yield inbound_mail if inbound_mail
    end
  end

  def process_message_id(message_id_with_seq)
    seq_no, message_id = message_id_with_seq

    if message_id.blank?
      Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Empty message id for #{channel.email} with seq no. <#{seq_no}>."
      return
    end

    # Check again right before the download, because another fetch job may have saved this email since the header pass.
    return if email_already_present?(message_id)

    # Fetch the original mail content using the sequence no.
    # BODY.PEEK[] avoids RFC822 parser failures seen with some IMAP servers.
    mail_str = imap_client.fetch(seq_no, 'BODY.PEEK[]')[0].attr['BODY[]']

    if mail_str.blank?
      Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Fetch failed for #{channel.email} with message-id <#{message_id}>."
      return
    end

    inbound_mail = build_mail_from_string(mail_str)
    mail_info_logger(inbound_mail, seq_no)
    inbound_mail
  end

  # Sends a FETCH command to retrieve data associated with a message in the mailbox.
  # You can send batches of message sequence number in `.fetch` method.
  def fetch_message_ids_with_sequence
    seq_nums = fetch_available_mail_sequence_numbers

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Fetching mails from #{channel.email}, found #{seq_nums.length}."

    message_ids_with_seq = []
    seq_nums.each_slice(MAX_MESSAGES_PER_SYNC).each do |batch|
      append_message_ids_for_batch(batch, message_ids_with_seq)
      if message_ids_with_seq.length >= MAX_MESSAGES_PER_SYNC
        Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Reached MAX_MESSAGES_PER_SYNC=#{MAX_MESSAGES_PER_SYNC} for #{channel.email}, stopping sync."
        break
      end
    end

    message_ids_with_seq
  end

  def append_message_ids_for_batch(batch, message_ids_with_seq)
    # Fetch only message-id only without mail body or contents.
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Starting header batch of #{batch.length} for #{channel.email}"
    batch_message_ids = imap_client.fetch(batch, HEADER_FETCH_ATTR)
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Fetching the batch for #{channel.email}. Found #{batch_message_ids&.length} messages."

    # .fetch returns an array of Net::IMAP::FetchData or nil
    # (instead of an empty array) if there is no matching message.
    if batch_message_ids.blank?
      Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Fetching the batch failed for #{channel.email}."
      return
    end

    new_message_entries(with_full_headers_for_empty_sections(batch_message_ids)).each do |entry|
      message_ids_with_seq.push(entry)
      break if message_ids_with_seq.length >= MAX_MESSAGES_PER_SYNC
    end
  end

  # Some servers answer HEADER.FIELDS with an empty section (reported for DavMail and Tencent Exmail).
  # Refetch only those emails with full headers, so their mail still imports, and log it to see which servers do this.
  def with_full_headers_for_empty_sections(batch_message_ids)
    empty_seqnos = batch_message_ids.select { |data| header_fields(data).blank? }.map(&:seqno)
    return batch_message_ids if empty_seqnos.empty?

    Rails.logger.warn "[IMAP::FETCH_EMAIL_SERVICE] Empty HEADER.FIELDS section for #{empty_seqnos.length} of " \
                      "#{batch_message_ids.length} emails from #{channel.email} on #{channel.imap_address}, fetching full headers."
    full_headers = imap_client.fetch(empty_seqnos, FULL_HEADER_FETCH_ATTR).to_a.index_by(&:seqno)
    batch_message_ids.map { |data| full_headers.fetch(data.seqno, data) }
  end

  # Returns [seqno, message_id] pairs for emails in the batch that are not saved or recently deleted.
  def new_message_entries(batch_message_ids)
    entries = batch_message_ids.filter_map { |data| build_message_id_entry(data) }
    present = already_present_message_ids(entries.map(&:last))
    entries.reject { |_seqno, message_id| present.include?(message_id) }
  end

  def build_message_id_entry(data)
    mail = build_mail_from_string(header_fields(data))
    return nil if MailPresenter.new(mail, channel.account).notification_email_from_chatwoot?

    message_id = mail.message_id
    return nil if message_id.blank?

    [data.seqno, message_id]
  end

  def header_fields(data)
    data.attr.find { |key, _value| key.to_s.upcase.start_with?(HEADER_RESPONSE_PREFIX) }&.last.to_s
  end

  # Sends a SEARCH command to search the mailbox for messages that were
  # created between yesterday (or given date) and today and returns message sequence numbers.
  # Return <message set>
  def fetch_available_mail_sequence_numbers
    imap_client.search(['SINCE', since])
  end

  def build_imap_client
    imap = SafeMailServer::ImapClient.new(channel.imap_address, port: channel.imap_port, ssl: channel.imap_enable_ssl)
    Imap::Authentication.authenticate!(imap, authentication_type, channel.imap_login, imap_password)

    imap.select('INBOX')
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] IMAP connection established for #{channel.email}"
    imap
  rescue StandardError
    # A failed login never reaches @imap_client, so close this socket here before the job handles the error.
    disconnect_imap(imap) if imap
    raise
  end

  # A dropped socket makes logout raise EOFError, Errno::EPIPE or an SSL error, which are not Net::IMAP::Error.
  def terminate_imap_connection
    @imap_client.logout
  rescue Net::IMAP::Error, IOError, SystemCallError, OpenSSL::SSL::SSLError => e
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Logout failed for #{channel.email} - #{e.class}: #{e.message}"
  ensure
    disconnect_imap(@imap_client)
  end

  # net-imap re-raises socket shutdown errors from disconnect. Rescue them so they never hide the error that ended the fetch.
  def disconnect_imap(imap)
    imap.disconnect
  rescue IOError, SystemCallError, OpenSSL::SSL::SSLError => e
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Disconnect failed for #{channel.email} - #{e.class}: #{e.message}"
  end

  def build_mail_from_string(raw_email_content)
    Mail.read_from_string(raw_email_content)
  end

  def since
    previous_day = Time.zone.today - (interval || 1).to_i
    previous_day.strftime('%d-%b-%Y')
  end
end
