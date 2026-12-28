class ArticleVersion < ApplicationRecord
  belongs_to :account
  belongs_to :article
  belongs_to :user, optional: true

  validates :content, length: { maximum: 50_000 }
end
