require 'rails_helper'

RSpec.describe ArticleVersionable do
  let(:account) { create(:account).tap { |account| account.enable_features!('article_version_history') } }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:portal) { create(:portal, account: account) }

  def create_article(**attributes)
    create(:article, account: account, portal: portal, author: admin, title: 'Refund policy', content: '30 days', **attributes)
  end

  describe 'recording versions' do
    it 'saves a version when an article is created as published' do
      article = create_article

      expect(article.versions.map { |version| [version.title, version.content] }).to eq([['Refund policy', '30 days']])
    end

    it 'saves versions even when the account does not have version history' do
      account.disable_features!('article_version_history')
      article = create_article
      article.update!(content: '14 days')

      expect(article.versions.pluck(:content)).to eq(['14 days', '30 days'])
    end

    it 'does not save a version for a draft article' do
      article = create_article(status: :draft)
      article.update!(content: 'still editing')

      expect(article.versions).to be_empty
    end

    it 'saves a version when a draft article is published' do
      article = create_article(status: :draft)
      article.update!(status: :published)

      expect(article.versions.pluck(:content)).to eq(['30 days'])
    end

    it 'saves a version each time published content changes, newest first' do
      article = create_article
      article.update!(content: '14 days')

      expect(article.versions.pluck(:content)).to eq(['14 days', '30 days'])
    end

    it 'records the current user as the publisher' do
      Current.user = admin
      article = create_article

      expect(article.versions.first.user).to eq(admin)
    ensure
      Current.reset
    end

    it 'does not save a version for draft field or metadata changes' do
      article = create_article
      article.update!(draft_title: 'New title', draft_content: '14 days', position: 5, description: 'Updated')

      expect(article.versions.count).to eq(1)
    end

    it 'does not save a duplicate when republishing unchanged text' do
      article = create_article
      article.update!(status: :archived)
      article.update!(status: :published)

      expect(article.versions.count).to eq(1)
    end

    it 'saves the previous live text first for an article published before history existed' do
      article = create_article
      article.versions.delete_all
      previous_updated_at = article.reload.updated_at

      article.update!(content: '14 days')

      expect(article.versions.pluck(:content)).to eq(['14 days', '30 days'])
      expect(article.versions.last.user).to be_nil
      expect(article.versions.last.created_at).to be_within(1.second).of(previous_updated_at)
    end

    it 'saves the live text when an article published before history existed moves to draft' do
      article = create_article
      article.versions.delete_all

      article.update!(status: :draft)
      article.update!(content: '14 days')
      article.update!(status: :published)

      expect(article.reload.versions.pluck(:content)).to eq(['14 days', '30 days'])
    end

    it 'keeps only the latest 20 versions' do
      article = create_article
      21.times { |index| article.update!(content: "version #{index}") }

      expect(article.versions.count).to eq(ArticleVersionable::MAX_VERSIONS)
      expect(article.versions.first.content).to eq('version 20')
      expect(article.versions.pluck(:content)).not_to include('30 days', 'version 0')
    end

    it 'deletes versions with the article' do
      article = create_article

      expect { article.destroy! }.to change(ArticleVersion, :count).by(-1)
    end
  end

  describe '#restore_version!' do
    it 'loads the version into the draft without changing the live article' do
      article = create_article
      old_version = article.versions.first
      article.update!(title: 'Refunds', content: '14 days')
      live_updated_at = article.reload.updated_at

      article.restore_version!(old_version)
      article.reload

      expect(article.draft_title).to eq('Refund policy')
      expect(article.draft_content).to eq('30 days')
      expect(article.title).to eq('Refunds')
      expect(article.content).to eq('14 days')
      expect(article.updated_at).to eq(live_updated_at)
      expect(article.versions.count).to eq(2)
    end

    it 'clears the pending draft when the version matches the live article' do
      article = create_article
      live_version = article.versions.first
      article.update!(draft_title: 'Refunds', draft_content: '14 days')

      article.restore_version!(live_version)
      article.reload

      expect(article.draft_title).to be_nil
      expect(article.draft_content).to be_nil
      expect(article.title).to eq('Refund policy')
      expect(article.content).to eq('30 days')
    end

    it 'writes the version straight into an unpublished article like an ordinary edit' do
      article = create_article
      old_version = article.versions.first
      article.update!(title: 'Refunds', content: '14 days')
      article.update!(status: :draft, draft_title: 'Stale', draft_content: 'stale draft')

      article.restore_version!(old_version)
      article.reload

      expect(article.title).to eq('Refund policy')
      expect(article.content).to eq('30 days')
      expect(article.draft_title).to be_nil
      expect(article.draft_content).to be_nil
      expect(article.versions.count).to eq(2)
    end
  end
end
