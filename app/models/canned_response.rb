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
    table = arel_table
    pattern = PersianSearchPattern.build(search)
    order_case = Arel::Nodes::Case.new
                                  .when(table[:short_code].matches_regexp(PersianSearchPattern.build(search, prefix: true), false)).then(1)
                                  .when(table[:short_code].matches_regexp(pattern, false)).then(0.5)
                                  .when(table[:content].matches_regexp(pattern, false)).then(0.2)
                                  .else(0)

    order(order_case.desc)
  }

  private

  def validate_files_limit
    limit = Message::NUMBER_OF_PERMITTED_ATTACHMENTS
    errors.add(:files, I18n.t('errors.attachments.too_many', limit: limit)) if files.size > limit
  end
end
