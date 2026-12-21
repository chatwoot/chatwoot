# == Schema Information
#
# Table name: article_versions
#
#  id         :bigint           not null, primary key
#  content    :text
#  title      :string
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  article_id :bigint           not null
#  user_id    :bigint
#
# Indexes
#
#  index_article_versions_on_account_id                 (account_id)
#  index_article_versions_on_article_id_and_created_at  (article_id,created_at)
#
class ArticleVersion < ApplicationRecord
  belongs_to :account
  belongs_to :article
  belongs_to :user, optional: true

  validates :content, length: { maximum: 50_000 }
end
