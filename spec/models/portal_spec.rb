require 'rails_helper'

RSpec.describe Portal do
  context 'with validations' do
    it { is_expected.to validate_presence_of(:account_id) }
    it { is_expected.to validate_presence_of(:slug) }
    it { is_expected.to validate_presence_of(:name) }
  end

  describe 'associations' do
    it { is_expected.to belong_to(:account) }
    it { is_expected.to have_many(:categories) }
    it { is_expected.to have_many(:folders) }
    it { is_expected.to have_many(:articles) }
    it { is_expected.to have_many(:inboxes) }
  end

  describe 'validations' do
    let!(:account) { create(:account) }
    let!(:portal) { create(:portal, account_id: account.id) }

    context 'when set portal config' do
      it 'Adds default allowed_locales en' do
        expect(portal.config).to be_present
        expect(portal.config['allowed_locales']).to eq(['en'])
        expect(portal.config['default_locale']).to eq('en')
        expect(portal.config['draft_locales']).to eq([])
      end

      it 'Does not allow any other config than allowed_locales' do
        portal.update(config: { 'some_other_key': 'test_value' })
        expect(portal).not_to be_valid
        expect(portal.errors.full_messages[0]).to eq('Config in portal on some_other_key is not supported.')
      end

      it 'falls back to no drafted locales for existing portals' do
        portal.config = { 'allowed_locales' => %w[en es], 'default_locale' => 'en' }

        expect(portal.draft_locale_codes).to eq([])
        expect(portal.public_locale_codes).to eq(%w[en es])
      end

      it 'preserves drafted locales when draft_locales is omitted on update' do
        portal.update!(config: { allowed_locales: %w[en es fr], draft_locales: ['es'], default_locale: 'en' })

        portal.assign_attributes(config: { allowed_locales: %w[en es fr], default_locale: 'en' })
        portal.valid?

        expect(portal.config['draft_locales']).to eq(['es'])
      end

      it 'does not allow drafting the default locale' do
        portal.update(config: { allowed_locales: %w[en es], draft_locales: ['en'], default_locale: 'en' })

        expect(portal).not_to be_valid
        expect(portal.errors.full_messages).to include('Config default locale cannot be drafted.')
      end

      it 'converts empty string to nil' do
        portal.update(custom_domain: '')
        expect(portal.custom_domain).to be_nil
      end

      context 'with locale_translations' do
        it 'allows valid locale translations' do
          portal.update(config: { allowed_locales: %w[en es], default_locale: 'en',
                                  locale_translations: { 'es' => { 'name' => 'Centro', 'page_title' => 'Título', 'header_text' => 'Hola' } } })

          expect(portal).to be_valid
        end

        it 'rejects unknown fields within a locale translation' do
          portal.update(config: { allowed_locales: %w[en es], default_locale: 'en',
                                  locale_translations: { 'es' => { 'tagline' => 'nope' } } })

          expect(portal).not_to be_valid
        end

        it 'retains a locale override after it becomes the default so it can still be edited' do
          portal.update!(config: { allowed_locales: %w[en es], default_locale: 'en',
                                   locale_translations: { 'es' => { 'name' => 'Centro' } } })

          portal.update!(config: { allowed_locales: %w[en es], default_locale: 'es' })

          expect(portal.config['locale_translations']).to eq({ 'es' => { 'name' => 'Centro' } })
        end
      end

      context 'with footer settings' do
        let(:footer_columns) { [{ name: 'Legal', links: [{ label: 'Imprint', url: 'https://example.com/imprint' }] }] }

        it 'allows footer text and columns of http(s) links' do
          portal.update(config: { footer_text: '© Acme GmbH', footer_columns: footer_columns })

          expect(portal).to be_valid
          expect(portal.config['footer_text']).to eq('© Acme GmbH')
          expect(portal.config['footer_columns']).to eq(
            [{ 'name' => 'Legal', 'links' => [{ 'label' => 'Imprint', 'url' => 'https://example.com/imprint' }] }]
          )
        end

        it 'rejects a footer link whose url is not http(s)' do
          portal.update(config: { footer_columns: [{ name: 'Legal', links: [{ label: 'Imprint', url: 'javascript:alert(1)' }] }] })
          expect(portal).not_to be_valid

          multiline_url = "javascript:alert(1)\nhttps://example.com"
          portal.reload.update(config: { footer_columns: [{ name: 'Legal', links: [{ label: 'Imprint', url: multiline_url }] }] })
          expect(portal).not_to be_valid
        end

        it 'rejects a footer link whose url has no host' do
          portal.update(config: { footer_columns: [{ name: 'Legal', links: [{ label: 'Imprint', url: 'https://?' }] }] })

          expect(portal).not_to be_valid
        end

        it 'rejects a footer link with a blank label' do
          portal.update(config: { footer_columns: [{ name: 'Legal', links: [{ label: ' ', url: 'https://example.com/imprint' }] }] })

          expect(portal).not_to be_valid
        end

        it 'rejects more columns or links than the limits' do
          links = Array.new(PortalConfigSchema::FOOTER_LINK_LIMIT + 1) { |index| { label: "Link #{index}", url: "https://example.com/#{index}" } }
          portal.update(config: { footer_columns: [{ name: 'Legal', links: links }] })
          expect(portal).not_to be_valid

          portal.reload.update(config: { footer_columns: Array.new(PortalConfigSchema::FOOTER_COLUMN_LIMIT + 1) { footer_columns.first } })
          expect(portal).not_to be_valid
        end
      end
    end
  end

  describe '#layout' do
    let(:account) { create(:account) }

    it 'stores the documentation layout on a new portal' do
      portal = create(:portal, account_id: account.id)

      expect(portal.reload.config['layout']).to eq('documentation')
    end

    it 'keeps the layout chosen while creating the portal' do
      portal = create(:portal, account_id: account.id, config: { layout: 'classic' })

      expect(portal.reload.layout).to eq('classic')
    end

    it 'keeps a portal without a stored layout on classic when it is saved again' do
      portal = build(:portal, account_id: account.id)
      portal.save!(validate: false)

      portal.update!(name: 'Renamed portal')

      expect(portal.reload.layout).to eq('classic')
      expect(portal.config).not_to have_key('layout')
    end
  end

  describe '#widget_data' do
    it 'exposes only the slug and allowed locales' do
      portal = create(:portal, slug: 'docs', custom_domain: 'docs.example.com', config: { allowed_locales: %w[en es] })

      expect(portal.widget_data).to eq(slug: 'docs', config: { allowed_locales: %w[en es] })
    end
  end

  describe 'password protection' do
    let(:portal) { create(:portal) }

    it 'is public by default' do
      expect(portal.visibility).to eq('public')
      expect(portal.password_protected?).to be(false)
    end

    it 'requires a password to become password protected' do
      portal.update(config: { visibility: 'private_with_password' })

      expect(portal.errors[:password]).to include("can't be blank")
    end

    it 'rejects an unsupported visibility' do
      portal.update(config: { visibility: 'secret' })

      expect(portal).not_to be_valid
    end

    it 'cannot be password protected while linked to an inbox' do
      create(:inbox, account: portal.account, portal: portal)

      portal.update(config: { visibility: 'private_with_password' }, password: 'opensesame1')

      expect(portal.errors[:base]).to include('Remove this help center from its inboxes before password protecting it')
    end

    context 'when password protected' do
      before { portal.update!(config: { visibility: 'private_with_password' }, password: 'opensesame1') }

      it 'authenticates the password' do
        expect(portal.password_protected?).to be(true)
        expect(portal.authenticate('opensesame1')).to eq(portal)
        expect(portal.authenticate('wrong-password')).to be(false)
      end

      it 'keeps the password when other settings change' do
        portal.reload.update!(name: 'Renamed', config: { layout: 'documentation' })

        expect(portal.reload.password_protected?).to be(true)
        expect(portal.authenticate('opensesame1')).to eq(portal)
      end

      it 'removes the password when made public' do
        portal.update!(config: { visibility: 'public' })

        expect(portal.reload.password_digest).to be_nil
      end

      it 'leaves the password digest out of the serialized portal' do
        expect(portal.as_json.keys).not_to include('password_digest')
        expect(portal.to_json).not_to include(portal.password_digest)
      end
    end
  end

  describe '#localized_value' do
    let!(:account) { create(:account) }
    let!(:portal) do
      create(:portal, account_id: account.id, name: 'Help Center', page_title: 'Help Center | Acme',
                      config: { allowed_locales: %w[en es], default_locale: 'en',
                                locale_translations: { 'es' => { 'name' => 'Centro de ayuda' } } })
    end

    it 'returns the override for the requested locale' do
      expect(portal.localized_value('name', 'es')).to eq('Centro de ayuda')
    end

    it 'falls back to the base column when the locale has no override for the field' do
      expect(portal.localized_value('page_title', 'es')).to eq('Help Center | Acme')
    end

    it 'falls back to the base column when the locale has no overrides at all' do
      expect(portal.localized_value('name', 'fr')).to eq('Help Center')
    end

    it 'keeps serving the override for a locale that has become the default' do
      portal.update!(config: { allowed_locales: %w[en es], default_locale: 'es' })

      expect(portal.localized_value('name', 'es')).to eq('Centro de ayuda')
    end

    it "inherits the default locale's override for a locale without its own" do
      portal.update!(config: { allowed_locales: %w[en es fr], default_locale: 'es' })

      expect(portal.localized_value('name', 'fr')).to eq('Centro de ayuda')
    end

    it 'uses the default locale when no locale is given' do
      expect(portal.localized_value('name')).to eq('Help Center')
    end
  end

  describe '#display_title' do
    let!(:account) { create(:account) }

    it 'prefers the localized page_title' do
      portal = create(:portal, account_id: account.id, name: 'Help Center', page_title: 'Help Center | Acme',
                               config: { allowed_locales: %w[en es], default_locale: 'en',
                                         locale_translations: { 'es' => { 'page_title' => 'Centro | Acme' } } })

      expect(portal.display_title('es')).to eq('Centro | Acme')
    end

    it 'falls back to the localized name when no page_title is set' do
      portal = create(:portal, account_id: account.id, name: 'Help Center',
                               config: { allowed_locales: %w[en es], default_locale: 'en',
                                         locale_translations: { 'es' => { 'name' => 'Centro de ayuda' } } })

      expect(portal.display_title('es')).to eq('Centro de ayuda')
    end

    it 'uses the base values for the default locale' do
      portal = create(:portal, account_id: account.id, name: 'Help Center', page_title: 'Help Center | Acme')

      expect(portal.display_title).to eq('Help Center | Acme')
    end
  end

  describe '#help_center_url' do
    let(:portal) { build(:portal) }

    it 'uses the custom domain over the configured Help Center URL and adds https' do
      portal.custom_domain = 'docs.example.com'

      with_modified_env(HELPCENTER_URL: 'https://help.example.com') do
        expect(portal.help_center_url).to eq('https://docs.example.com')
      end
    end

    it 'uses HELPCENTER_URL before FRONTEND_URL and drops a trailing slash' do
      with_modified_env(HELPCENTER_URL: 'https://help.example.com/', FRONTEND_URL: 'https://app.example.com') do
        expect(portal.help_center_url).to eq('https://help.example.com')
      end
    end
  end

  describe 'search indexing' do
    let!(:account) { create(:account) }
    let(:author) { create(:user, account: account) }
    let!(:portal) { create(:portal, account_id: account.id) }
    let!(:visible_article) { create(:article, portal: portal, account: account, author: author, status: :published) }
    let!(:hidden_article) do
      create(:article, portal: portal, account: account, author: author, status: :published, meta: { 'noindex' => true })
    end

    before { create(:article, portal: portal, account: account, author: author, status: :draft) }

    it 'is enabled by default' do
      expect(portal.search_indexing_disabled?).to be(false)
    end

    it 'returns published articles that are not hidden from search' do
      expect(portal.search_indexable_articles).to contain_exactly(visible_article)
      expect(portal.search_indexable_articles).not_to include(hidden_article)
    end

    it 'leaves out articles whose public locale is a draft or not allowed' do
      portal.update!(config: portal.config.merge('allowed_locales' => %w[en es fr], 'draft_locales' => ['es']))
      draft_locale_article = create(:article, portal: portal, account: account, author: author, status: :published, locale: 'es')
      removed_locale_article = create(:article, portal: portal, account: account, author: author, status: :published, locale: 'de')
      public_category = create(:category, portal: portal, account: account, locale: 'fr', slug: 'public-fr')
      draft_category = create(:category, portal: portal, account: account, locale: 'es', slug: 'draft-es')
      in_public_category = create(:article, portal: portal, account: account, author: author, status: :published,
                                            locale: 'es', category: public_category)
      in_draft_category = create(:article, portal: portal, account: account, author: author, status: :published,
                                           locale: 'en', category: draft_category)

      expect(portal.search_indexable_articles).to include(visible_article, in_public_category)
      expect(portal.search_indexable_articles).not_to include(draft_locale_article, removed_locale_article, in_draft_category)
    end

    it 'returns no articles when the portal is hidden from search' do
      portal.update!(config: portal.config.merge('disable_search_indexing' => true))

      expect(portal.search_indexing_disabled?).to be(true)
      expect(portal.search_indexable_articles).to be_empty
    end

    it 'rejects a non-boolean disable_search_indexing value' do
      portal.config = portal.config.merge('disable_search_indexing' => 'true')

      expect(portal).not_to be_valid
    end
  end
end
