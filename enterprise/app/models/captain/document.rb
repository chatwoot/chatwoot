# == Schema Information
#
# Table name: captain_documents
#
#  id                     :bigint           not null, primary key
#  content                :text
#  content_fingerprint    :string
#  external_link          :text             not null
#  last_sync_attempted_at :datetime
#  last_sync_error_code   :string
#  last_synced_at         :datetime
#  metadata               :jsonb
#  name                   :string
#  status                 :integer          default("in_progress"), not null
#  sync_status            :integer
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#  account_id             :bigint           not null
#  assistant_id           :bigint           not null
#
# Indexes
#
#  idx_captain_documents_on_account_assistant_sync_stats        (account_id,assistant_id,sync_status,last_synced_at)
#  idx_captain_documents_on_assistant_id_and_external_link_md5  (assistant_id, md5(external_link)) UNIQUE
#  index_captain_documents_on_account_id                        (account_id)
#  index_captain_documents_on_account_id_and_sync_status        (account_id,sync_status)
#  index_captain_documents_on_assistant_id                      (assistant_id)
#  index_captain_documents_on_status                            (status)
#
class Captain::Document < ApplicationRecord
  class LimitExceededError < StandardError; end
  SYNC_STALE_TIMEOUT = 2.hours
  self.table_name = 'captain_documents'

  belongs_to :assistant, class_name: 'Captain::Assistant'
  has_many :responses, class_name: 'Captain::AssistantResponse', dependent: :destroy, as: :documentable
  belongs_to :account
  has_one_attached :pdf_file
  store_accessor :metadata, :content_fingerprint, :last_sync_error_code, :sync_step, :openai_file_id
  include Concerns::CaptainMarkdownDocumentable

  validates :external_link, presence: true, unless: :file_attached?
  validates :external_link, uniqueness: { scope: :assistant_id }, allow_blank: true
  validates :content, length: { maximum: 200_000 }
  validates :pdf_file, presence: true, if: :pdf_document?
  validate :validate_pdf_format, if: :pdf_document?
  validate :validate_pdf_file_size, if: -> { pdf_file.attached? }
  validate :validate_single_file_attachment
  before_validation :ensure_account_id
  before_validation :set_external_link_for_pdf
  before_validation :normalize_external_link

  enum :status, {
    in_progress: 0,
    available: 1
  }

  enum :sync_status, { syncing: 0, synced: 1, failed: 2 }, prefix: :sync

  before_create :ensure_within_plan_limit
  before_destroy :wait_for_faq_generation_to_save, prepend: true
  after_create_commit :enqueue_crawl_job
  after_create_commit :update_document_usage
  after_destroy :update_document_usage
  after_commit :enqueue_response_builder_job
  scope :ordered, -> { order(created_at: :desc) }

  scope :for_account, ->(account_id) { where(account_id: account_id) }
  scope :for_assistant, ->(assistant_id) { where(assistant_id: assistant_id) }
  # The third argument of the Arel LIKE helpers makes the match case-sensitive (LIKE, not ILIKE).
  scope :syncable, -> { where.not(arel_table[:external_link].matches_any(['PDF:%', 'MARKDOWN:%', '%.pdf'], nil, true)) }
  scope :pdf_documents, -> { where(arel_table[:external_link].matches_any(['PDF:%', '%.pdf'], nil, true)) }
  scope :sync_in_progress, -> { sync_syncing.where(arel_table[:last_sync_attempted_at].gteq(SYNC_STALE_TIMEOUT.ago)) }
  scope :stale, lambda { |stale_before|
    sync_failed.or(sync_synced.where(arel_table[:last_synced_at].lt(stale_before)))
  }
  # Documents the scheduler should sync again: synced or failed before due_before, or stuck syncing since stuck_before.
  scope :due_for_sync, lambda { |due_before, stuck_before|
    sync_synced.where(arel_table[:last_synced_at].lt(due_before))
               .or(sync_failed.where(arel_table[:last_sync_attempted_at].lt(due_before)))
               .or(sync_syncing.where(arel_table[:last_sync_attempted_at].lt(stuck_before)))
  }
  scope :synced_since, lambda { |time|
    sync_synced.where(arel_table[:last_synced_at].gteq(time))
  }

  def pdf_document?
    return true if pdf_file.attached? && pdf_file.blob.content_type == 'application/pdf'
    return true if external_link&.start_with?('PDF:')

    external_link&.ends_with?('.pdf')
  end

  def file_document?
    pdf_document? || markdown_document?
  end

  def content_type
    attached_file&.blob&.content_type
  end

  def file_size
    attached_file&.blob&.byte_size
  end

  def store_openai_file_id(file_id)
    update!(openai_file_id: file_id)
  end

  def display_url
    return Rails.application.routes.url_helpers.rails_blob_url(attached_file, only_path: false) if attached_file
    return external_link if external_link.present? && !file_document?

    external_link
  end

  def customer_visible_source_url
    return unless customer_visible_source?

    url = external_link.presence
    return unless url

    uri = URI.parse(url)
    return unless customer_visible_uri?(uri)
    return if File.extname(uri.path).casecmp('.pdf').zero?

    uri.to_s
  rescue URI::InvalidURIError
    nil
  end

  def to_llm_metadata
    { document_id: id, assistant_id: assistant_id, external_link: external_link }
  end

  def syncable?
    !file_document?
  end

  def auto_sync_enabled?
    account.feature_enabled?('captain_document_auto_sync') && assistant.feature_document_auto_sync
  end

  def sync_stale?
    sync_syncing? && (last_sync_attempted_at.blank? || last_sync_attempted_at < SYNC_STALE_TIMEOUT.ago)
  end

  def sync_in_progress?
    sync_syncing? && !sync_stale?
  end

  private

  def wait_for_faq_generation_to_save
    self.class.where(id: id).lock.pick(:id)
  end

  def customer_visible_source?
    !file_document?
  end

  def customer_visible_uri?(uri)
    return false unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.blank?

    addresses = SsrfFilter::DEFAULT_RESOLVER.call(uri.host)
    addresses.present? && addresses.all? { |ip| publicly_routable_address?(ip) }
  rescue Resolv::ResolvError, Resolv::ResolvTimeout, IPAddr::InvalidAddressError
    false
  end

  def publicly_routable_address?(ip)
    return false if ip.ipv6? && SsrfFilter::NAT64_LOCAL_PREFIX.dup.include?(ip)

    blocked_ranges = ip.ipv4? ? SsrfFilter::IPV4_BLACKLIST : SsrfFilter::IPV6_BLACKLIST
    blocked_ranges.none? { |range| range.include?(ip) }
  end

  def enqueue_crawl_job
    return if status != 'in_progress'

    Captain::Documents::CrawlJob.perform_later(self)
  end

  def enqueue_response_builder_job
    return unless should_enqueue_response_builder?

    Captain::Documents::ResponseBuilderJob.perform_later(self)
  end

  def should_enqueue_response_builder?
    return false if destroyed?
    return false unless available?

    return saved_change_to_status? if pdf_document?

    (saved_change_to_status? || saved_change_to_content?) && content.present?
  end

  def update_document_usage
    account.update_document_usage
  end

  def ensure_account_id
    self.account_id = assistant&.account_id
  end

  def ensure_within_plan_limit
    limits = account.usage_limits[:captain][:documents]
    raise LimitExceededError, I18n.t('captain.documents.limit_exceeded') unless limits[:current_available].positive?
  end

  def validate_pdf_format
    return unless pdf_file.attached?

    errors.add(:pdf_file, I18n.t('captain.documents.pdf_format_error')) unless pdf_file.blob.content_type == 'application/pdf'
  end

  def validate_pdf_file_size
    return unless pdf_file.attached?

    return unless pdf_file.blob.byte_size > 10.megabytes

    errors.add(:pdf_file, I18n.t('captain.documents.pdf_size_error'))
  end

  def validate_single_file_attachment
    return unless pdf_file.attached? && markdown_file.attached?

    errors.add(:base, I18n.t('captain.documents.multiple_files_error'))
  end

  def set_external_link_for_pdf
    return unless pdf_file.attached? && external_link.blank?

    # Set a unique external_link for PDF files
    # Format: PDF: filename_timestamp (without extension)
    timestamp = Time.current.strftime('%Y%m%d%H%M%S')
    self.external_link = "PDF: #{pdf_file.filename.base}_#{timestamp}"
  end

  def attached_file
    return pdf_file if pdf_file.attached?
    return markdown_file if markdown_file.attached?
  end

  def file_attached?
    attached_file.present?
  end

  def normalize_external_link
    return if external_link.blank?
    return if file_document?

    self.external_link = external_link.delete_suffix('/')
  end
end
