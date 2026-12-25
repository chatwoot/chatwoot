class Captain::Tools::FirecrawlParserJob < ApplicationJob
  FAILED_PAGE_RETRY_WINDOW = 30.minutes

  queue_as :low

  def perform(assistant_id:, payload:)
    assistant = Captain::Assistant.find(assistant_id)
    metadata = payload[:metadata]

    canonical_url = normalize_link(metadata['sourceURL'].presence || metadata['url'])
    document = assistant.documents.find_or_initialize_by(
      external_link: canonical_url
    )

    error_code = page_error_code(payload)
    return handle_failed_page(document, error_code, metadata['statusCode']) if error_code

    document.update!(
      content: payload[:markdown],
      name: metadata['title'],
      status: :available,
      sync_status: :synced,
      last_synced_at: Time.current,
      last_sync_attempted_at: Time.current,
      last_sync_error_code: nil
    )
  rescue StandardError => e
    raise "Failed to parse FireCrawl data: #{e.message}"
  end

  private

  def page_error_code(payload)
    status_code = payload[:metadata]['statusCode']
    return Captain::Documents::SinglePageFetcher.http_error_code(status_code) if status_code.present? && !(200..299).cover?(status_code)
    return if payload[:markdown].present?

    status_code.present? ? 'content_empty' : 'fetch_failed'
  end

  def handle_failed_page(document, error_code, status_code)
    Rails.logger.warn(
      "[Captain::Tools::FirecrawlParserJob] Page not saved: account_id=#{document.assistant.account_id} " \
      "assistant_id=#{document.assistant_id} url=#{document.external_link} status_code=#{status_code} error_code=#{error_code}"
    )

    permanent = Captain::Documents::SyncService::PERMANENT_ERROR_CODES.include?(error_code)
    return if permanent && document.new_record?

    document.update!(
      status: :available,
      sync_status: :failed,
      last_sync_error_code: error_code,
      last_sync_attempted_at: Time.current
    )
    schedule_retry(document) unless permanent
  end

  def schedule_retry(document)
    Captain::Documents::PerformSyncJob.set(wait: rand(0..FAILED_PAGE_RETRY_WINDOW.to_i).seconds).perform_later(document)
  end

  def normalize_link(raw_url)
    raw_url.to_s.delete_suffix('/')
  end
end
