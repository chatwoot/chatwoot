# == Schema Information
#
# Table name: canned_responses
#
#  id            :integer          not null, primary key
#  content       :text
#  short_code    :string
#  visibility    :integer          default("shared"), not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :integer          not null
#  created_by_id :bigint
#

class CannedResponse < ApplicationRecord
  include AccountCacheRevalidator

  validates :content, presence: true
  validates :short_code, presence: true
  validates :account, presence: true
  validates :short_code, uniqueness: { scope: :account_id }
  validate :validate_files_limit

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  has_many_attached :files

  enum :visibility, { shared: 0, personal: 1 }, validate: true

  scope :visible_to, ->(user) { shared.or(personal.where(created_by: user)) }

  scope :order_by_search, lambda { |search|
    short_code_starts_with = sanitize_sql_array(['WHEN short_code ILIKE ? THEN 1', PersianSearchPattern.build(search, prefix: true)])
    short_code_like = sanitize_sql_array(['WHEN short_code ILIKE ? THEN 0.5', PersianSearchPattern.build(search)])
    content_like = sanitize_sql_array(['WHEN content ILIKE ? THEN 0.2', PersianSearchPattern.build(search)])

    order_clause = "CASE #{short_code_starts_with} #{short_code_like} #{content_like} ELSE 0 END"

    order(Arel.sql(order_clause) => :desc)
  }

  private

  def validate_files_limit
    limit = Message::NUMBER_OF_PERMITTED_ATTACHMENTS
    errors.add(:files, I18n.t('errors.attachments.too_many', limit: limit)) if files.size > limit
  end
end
