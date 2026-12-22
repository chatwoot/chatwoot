class TenantBrandingProfile < ApplicationRecord
  RESERVED_SUBDOMAINS = %w[api app mail smtp www].freeze
  HEX_COLOR_FORMAT = /\A#[0-9A-F]{6}\z/i

  belongs_to :account

  has_one_attached :logo
  has_one_attached :logo_dark
  has_one_attached :favicon

  before_validation :normalize_subdomain
  normalizes :sidebar_color, :sidebar_text_color, with: ->(value) { value.presence }

  validates :account_id, uniqueness: true
  # DNS is not managed here: a DNS-only wildcard record *.<base domain> points every subdomain at the VPS.
  validates :brand_name, :subdomain, presence: true
  validates :primary_color, format: { with: HEX_COLOR_FORMAT }
  validates :sidebar_color, :sidebar_text_color, format: { with: HEX_COLOR_FORMAT }, allow_nil: true
  validates :subdomain,
            format: { with: /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/ },
            exclusion: { in: RESERVED_SUBDOMAINS },
            uniqueness: { case_sensitive: false }
  validate :hostname_must_not_be_canonical
  validate :hostname_must_not_conflict_with_help_center
  validate :branding_assets_must_be_images

  scope :enabled, -> { where(enabled: true) }

  def hostname
    "#{subdomain}.#{self.class.base_domain}"
  end

  # Space-separated "R G B" channels, the format the dashboard's CSS color variables expect.
  def self.hex_to_rgb(hex)
    hex.delete_prefix('#').scan(/../).map { |component| component.to_i(16) }.join(' ') if hex
  end

  def self.base_domain
    ENV.fetch('TENANT_BRANDING_BASE_DOMAIN', 'techxanh.com').downcase
  end

  private

  def normalize_subdomain
    value = subdomain.to_s.strip.downcase
    suffix = ".#{self.class.base_domain}"
    self.subdomain = value.delete_suffix(suffix)
  end

  def hostname_must_not_conflict_with_help_center
    errors.add(:subdomain, 'is already used by a Help Center custom domain') if Portal.exists?(custom_domain: hostname)
  end

  def hostname_must_not_be_canonical
    canonical_host = URI.parse(ENV.fetch('FRONTEND_URL', '')).host
    errors.add(:subdomain, 'is reserved by the canonical frontend') if canonical_host == hostname
  rescue URI::InvalidURIError
    nil
  end

  def branding_assets_must_be_images
    %i[logo logo_dark favicon].each do |attachment_name|
      attachment = public_send(attachment_name)
      next unless attachment.attached?

      errors.add(attachment_name, 'must be smaller than 5 MB') if attachment.byte_size > 5.megabytes
      next if attachment.content_type.in?(%w[image/png image/webp image/jpeg image/svg+xml image/x-icon])

      errors.add(attachment_name, 'must be a PNG, WebP, JPEG, SVG, or ICO image')
    end
  end
end
