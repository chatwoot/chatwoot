require 'rails_helper'

RSpec.describe 'Public Help Center search', type: :request do
  let(:account) { create(:account) }
  let(:author) { create(:user, account: account) }
  let(:portal) do
    create(:portal, account: account, custom_domain: 'www.example.com',
                    config: { allowed_locales: %w[en hr], default_locale: 'en', layout: layout })
  end

  result_labels = {
    1 => 'Pronađen je 1 rezultat',
    2 => 'Pronađeno je 2 rezultata',
    5 => 'Pronađeno je 5 rezultata',
    21 => 'Pronađen je 21 rezultat'
  }.freeze

  frame_variants = [{}, { show_plain_layout: 'true' }].freeze

  %w[classic documentation].each do |portal_layout|
    context "with the #{portal_layout} layout" do
      let(:layout) { portal_layout }

      it 'keeps search result pages out of search engines without a canonical link' do
        create(:article, account: account, portal: portal, author: author, locale: 'hr', title: 'matchingcase')

        get "/hc/#{portal.slug}/hr/search", params: { query: 'matchingcase', page: 1 }

        expect(response).to have_http_status(:success)
        expect(response.headers['X-Robots-Tag']).to eq('noindex')
        expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
      end

      result_labels.each do |count, expected|
        it "renders the Croatian count for #{count} matching articles" do
          create_list(:article, count, account: account, portal: portal, author: author, locale: 'hr',
                                       title: 'matchingcase', content: 'Search count regression')

          get "/hc/#{portal.slug}/hr/search", params: { query: 'matchingcase' }

          expect(response).to have_http_status(:success)
          expect(response.body).to include(expected)
        end
      end

      it 'shows the empty result message for a nonmatching query' do
        create(:article, account: account, portal: portal, author: author, locale: 'hr', title: 'matchingcase')

        get "/hc/#{portal.slug}/hr/search", params: { query: 'missingcase' }

        expect(response).to have_http_status(:success)
        expect(response.body).to include('Nisu pronađeni rezultati')
        expect(response.body).not_to include('Pronađen je')
      end

      frame_variants.each do |frame_params|
        it "shows the plain search heading without an empty result message for a blank query #{frame_params}" do
          create(:article, account: account, portal: portal, author: author, locale: 'hr', title: 'matchingcase')

          get "/hc/#{portal.slug}/hr/search", params: frame_params

          expect(response).to have_http_status(:success)
          expect(Nokogiri::HTML5(response.body).at_css('title').text).to start_with("#{I18n.t('public_portal.search.results', locale: :hr)} |")
          expect(Nokogiri::HTML5(response.body).at_css('h1').text.strip).to eq(I18n.t('public_portal.search.results', locale: :hr))
          expect(response.body).not_to include('Rezultati pretraživanja za')
          expect(response.body).not_to include('Nisu pronađeni rezultati')
        end
      end
    end
  end
end
