require 'rails_helper'

RSpec.describe Captain::ToolsManifest::InstallService do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:latest_revision) { 'a' * 40 }
  let(:older_revision) { 'b' * 40 }
  let(:configuration) { { 'inputs' => { 'shop_domain' => 'acme.myshopify.com' }, 'secrets' => { 'access_token' => 'shpat_secret' } } }
  let(:manifest) do
    {
      'version' => '1.2.0',
      'kind' => 'captain_toolset',
      'name' => 'Shopify Support Tools',
      'author' => 'chatwoot',
      'description' => 'Look up Shopify orders for support conversations.',
      'headers' => { 'x-api-version' => '2026-05-01' },
      'inputs' => { 'shop_domain' => { 'label' => 'Shopify store domain', 'required' => true } },
      'secrets' => { 'access_token' => { 'label' => 'Admin API access token', 'type' => 'password', 'required' => true } },
      'tools' => [
        {
          'id' => 'get_order',
          'title' => 'Get Order',
          'description' => 'Retrieve an order by its ID.',
          'http_method' => 'GET',
          'endpoint_url' => 'https://${{ inputs.shop_domain }}/admin/api/orders/{{ order_id }}.json',
          'auth_type' => 'api_key',
          'auth_config' => { 'name' => 'X-Shopify-Access-Token', 'key' => '${{ secrets.access_token }}' },
          'param_schema' => [{ 'name' => 'order_id', 'type' => 'string', 'description' => 'The order ID', 'required' => true }]
        },
        {
          'id' => 'cancel_order',
          'title' => 'Cancel Order',
          'description' => 'Cancel an order by its ID.',
          'http_method' => 'POST',
          'endpoint_url' => 'https://${{ inputs.shop_domain }}/admin/api/orders/{{ order_id }}/cancel.json',
          'auth_type' => 'api_key',
          'auth_config' => { 'name' => 'X-Shopify-Access-Token', 'key' => '${{ secrets.access_token }}' },
          'param_schema' => [{ 'name' => 'order_id', 'type' => 'string', 'description' => 'The order ID', 'required' => true }],
          'enabled' => false
        }
      ]
    }
  end
  let(:manifest_yaml) { manifest.to_yaml }
  let(:latest_commit_url) { 'https://api.github.com/repos/chatwoot/tools/commits/HEAD' }
  let(:manifest_url) { "https://raw.githubusercontent.com/chatwoot/tools/#{latest_revision}/shopify/toolset.yml" }

  before do
    stub_request(:get, latest_commit_url).with(headers: { 'Accept' => 'application/vnd.github.sha' }).to_return(status: 200, body: latest_revision)
    stub_request(:get, manifest_url).to_return(status: 200, body: manifest_yaml)
  end

  def install(**overrides)
    described_class.new(assistant: assistant, source: 'chatwoot/tools/shopify', configuration: configuration, **overrides).perform
  end

  describe '#perform' do
    it 'installs every tool from the latest commit with install-time values filled in' do
      tools = install

      expect(tools.map(&:title)).to eq(['Get Order', 'Cancel Order'])
      tool = tools.first
      expect(tool.endpoint_url).to eq('https://acme.myshopify.com/admin/api/orders/{{ order_id }}.json')
      expect(tool.auth_config).to eq('name' => 'X-Shopify-Access-Token', 'key' => 'shpat_secret')
      expect(tool.headers).to eq('x-api-version' => '2026-05-01')
      expect(tools.map(&:enabled)).to eq([true, false])
    end

    it 'installs tools without email verification unless the manifest asks for it' do
      expect(install.map(&:requires_verified_customer?)).to eq([false, false])
    end

    context 'when a tool in the manifest requires email verification' do
      before do
        manifest['tools'].first['requires_email_verification'] = true
        stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
      end

      it 'installs that tool with email verification required' do
        expect(install.map(&:requires_verified_customer?)).to eq([true, false])
      end

      it 'keeps a setting the user changed when the same commit is installed again' do
        tools = install
        tools.first.update!(settings: { 'requires_email_verification' => false })

        parsed_manifest = Captain::ToolsManifest::Manifest.parse(manifest.to_yaml)

        expect(described_class.complete?(assistant.custom_tools.to_a, parsed_manifest, latest_revision)).to be(true)
        expect(install.map(&:requires_verified_customer?)).to eq([false, false])
      end
    end

    context 'when a tool in the manifest stores values' do
      before do
        manifest['tools'].first.merge!(
          'param_schema' => [{ 'name' => 'email', 'type' => 'string', 'description' => 'Email', 'source' => 'verified.email' }],
          'stores' => { 'customer_id' => 'customer.id' }
        )
        stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
      end

      it 'installs that tool with its stores' do
        expect(install.map(&:stores)).to eq([{ 'customer_id' => 'customer.id' }, {}])
      end

      it 'applies the stores on a reinstall when the same commit was installed without them' do
        tools = install
        tools.first.update_columns(stores: {}) # rubocop:disable Rails/SkipsModelValidations

        parsed_manifest = Captain::ToolsManifest::Manifest.parse(manifest.to_yaml)

        expect(described_class.complete?(assistant.custom_tools.to_a, parsed_manifest, latest_revision)).to be(false)
      end
    end

    context 'when a tool in the manifest has guards' do
      let(:guards) do
        { 'settings' => %w[max_amount],
          'rules' => [{ 'check' => 'at_most', 'value' => 'order.total', 'limit' => 'max_amount', 'reason' => 'Too much.' }] }
      end

      before do
        manifest['tools'].first.merge!(
          'param_schema' => [{ 'name' => 'order', 'type' => 'string', 'description' => 'Order', 'source' => 'stored.order_id' }],
          'guards' => guards
        )
        stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
      end

      it 'installs that tool with its guards and the limits unset' do
        tool = install.first

        expect(tool.guards).to eq(guards)
        expect(tool.settings.keys).to eq(['requires_email_verification'])
      end

      it 'keeps a saved limit the updated manifest still declares, and drops one it no longer declares' do
        tool = install.first
        tool.update!(settings: tool.settings.merge('max_amount' => 4900))
        updated_rule = guards['rules'].first.merge('limit' => 'max_total')

        manifest['tools'].first['guards'] = guards.merge('settings' => %w[max_amount max_total], 'rules' => guards['rules'] + [updated_rule])
        stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
        expect(install.first.settings).to eq('requires_email_verification' => false, 'max_amount' => 4900)

        manifest['tools'].first['guards'] = guards.merge('settings' => %w[max_total], 'rules' => [updated_rule])
        stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
        expect(install.first.settings).to eq('requires_email_verification' => false)
      end
    end

    it 'installs tools that call their endpoint with the install-time values and manifest headers' do
      allow(Resolv).to receive(:getaddresses).and_return(['23.227.38.33'])
      order_url = 'https://acme.myshopify.com/admin/api/orders/1001.json'
      stub_request(:get, order_url).to_return(status: 200, body: '{"id": 1001}')

      result = install.first.tool(assistant).perform(Struct.new(:state).new({}), order_id: '1001')

      expect(result).to eq('{"id": 1001}')
      expect(WebMock).to have_requested(:get, order_url)
        .with(headers: { 'X-Shopify-Access-Token' => 'shpat_secret', 'X-Api-Version' => '2026-05-01' })
    end

    it 'records where each tool came from' do
      tools = install

      expect(tools.first.source_metadata).to include(
        'source' => 'github',
        'repository' => 'chatwoot/tools',
        'path' => 'shopify',
        'tool_id' => 'get_order',
        'revision' => latest_revision,
        'version' => '1.2.0',
        'manifest_digest' => "sha256:#{Digest::SHA256.hexdigest(manifest_yaml)}"
      )
      expect(tools.map { |tool| tool.source_metadata['installation_id'] }.uniq.size).to eq(1)
    end

    it 'installs a specific commit without resolving the latest one' do
      stub_request(:get, "https://raw.githubusercontent.com/chatwoot/tools/#{older_revision}/shopify/toolset.yml")
        .to_return(status: 200, body: manifest_yaml)

      tools = install(revision: older_revision)

      expect(tools.first.source_metadata['revision']).to eq(older_revision)
      expect(WebMock).not_to have_requested(:get, latest_commit_url)
    end

    it 'returns the existing tools when the same commit is already installed' do
      existing_ids = install.map(&:id)

      tools = install(revision: latest_revision)

      expect(tools.map(&:id)).to match_array(existing_ids)
      expect(WebMock).to have_requested(:get, manifest_url).twice
      expect(assistant.custom_tools.count).to eq(2)
    end

    it 'restores tools deleted from an install at the same commit' do
      kept_tool, deleted_tool = install
      deleted_tool.destroy!

      tools = install(revision: latest_revision)

      expect(tools.map { |tool| tool.source_metadata['tool_id'] }).to contain_exactly('get_order', 'cancel_order')
      expect(tools.map(&:id)).to include(kept_tool.id)
      expect(tools.map { |tool| tool.source_metadata['installation_id'] }.uniq).to eq([kept_tool.source_metadata['installation_id']])
    end

    it 'returns the tools installed by a concurrent request instead of duplicating them' do
      existing_ids = install.map(&:id)
      service = described_class.new(assistant: assistant, source: 'chatwoot/tools/shopify', configuration: configuration)
      # Simulates a request that looked up installed tools before another install committed
      allow(service).to receive(:installed_tools).and_return([])

      tools = service.perform

      expect(tools.map(&:id)).to match_array(existing_ids)
      expect(assistant.custom_tools.count).to eq(2)
    end

    it 'treats differently capitalized sources as the same toolset' do
      existing_ids = install.map(&:id)

      tools = install(source: 'Chatwoot/Tools/shopify', revision: latest_revision)

      expect(tools.map(&:id)).to match_array(existing_ids)
      expect(assistant.custom_tools.count).to eq(2)
    end

    it 'treats folders that differ only by case as separate toolsets' do
      install
      stub_request(:get, "https://raw.githubusercontent.com/chatwoot/tools/#{latest_revision}/Shopify/toolset.yml")
        .to_return(status: 200, body: manifest.to_yaml)

      install(source: 'chatwoot/tools/Shopify')

      expect(assistant.custom_tools.count).to eq(4)
    end

    context 'when a different commit is already installed' do
      let!(:installed_tools) do
        stub_request(:get, "https://raw.githubusercontent.com/chatwoot/tools/#{older_revision}/shopify/toolset.yml")
          .to_return(status: 200, body: manifest_yaml)
        install(revision: older_revision)
      end

      before do
        installed_tools.first.update!(enabled: false)
        manifest['tools'].first['title'] = 'Find Order'
        manifest['tools'][1] = manifest['tools'][1].merge('id' => 'refund_order', 'title' => 'Refund Order', 'enabled' => true)
        stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
      end

      it 'updates matching tools in place and keeps their slug and enabled state' do
        tools = install

        updated = tools.find { |tool| tool.source_metadata['tool_id'] == 'get_order' }
        expect(updated.id).to eq(installed_tools.first.id)
        expect(updated.title).to eq('Find Order')
        expect(updated.slug).to eq(installed_tools.first.slug)
        expect(updated.enabled).to be(false)
        expect(updated.source_metadata['revision']).to eq(latest_revision)
        expect(updated.source_metadata['installation_id']).to eq(installed_tools.first.source_metadata['installation_id'])
      end

      it 'keeps the email verification setting of a tool that already exists' do
        manifest['tools'].first['requires_email_verification'] = true
        stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)

        updated = install.find { |tool| tool.source_metadata['tool_id'] == 'get_order' }

        expect(updated.id).to eq(installed_tools.first.id)
        expect(updated.requires_verified_customer?).to be(false)
      end

      it 'creates tools added to the manifest and deletes tools it dropped' do
        install

        expect(assistant.custom_tools.map { |tool| tool.source_metadata['tool_id'] }).to contain_exactly('get_order', 'refund_order')
      end
    end

    it 'rejects toolsets outside chatwoot/tools' do
      expect { install(source: 'chatwoot/support-tools/shopify') }.to raise_error(Captain::ToolsManifest::GithubSource::SourceError)
    end

    it 'rejects an abbreviated revision' do
      expect { install(revision: 'abc1234') }.to raise_error(described_class::InstallError, /40-character commit SHA/)
    end

    it 'rejects missing required values' do
      configuration['secrets'] = {}

      expect { install }.to raise_error(described_class::InstallError, /Admin API access token is required/)
    end

    it 'requires optional values that authentication depends on' do
      manifest['secrets']['access_token']['required'] = false
      stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
      configuration['secrets'] = {}

      expect { install }.to raise_error(described_class::InstallError, /Admin API access token is required/)
    end

    it 'accepts false for a required boolean value' do
      manifest['inputs']['sandbox'] = { 'label' => 'Sandbox mode', 'type' => 'boolean', 'required' => true }
      stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
      configuration['inputs']['sandbox'] = false

      expect(install.size).to eq(2)
    end

    context 'with typed configuration values' do
      before do
        manifest['inputs'].merge!(
          'region' => { 'label' => 'Region', 'type' => 'select', 'options' => %w[us eu] },
          'page_size' => { 'label' => 'Page size', 'type' => 'number' }
        )
        stub_request(:get, manifest_url).to_return(status: 200, body: manifest.to_yaml)
      end

      it 'accepts values matching their declared types' do
        configuration['inputs'].merge!('region' => 'eu', 'page_size' => '42')

        expect(install.size).to eq(2)
      end

      it 'rejects values that do not match their declared types' do
        [{ 'region' => 'apac' }, { 'page_size' => 'many' }, { 'shop_domain' => { 'host' => 'acme' } }].each do |values|
          invalid_configuration = configuration.deep_merge('inputs' => values)

          expect { install(configuration: invalid_configuration) }
            .to raise_error(described_class::InstallError, /has an invalid value/), "expected #{values} to be rejected"
        end
      end
    end

    it 'rejects values containing Liquid delimiters' do
      ['acme.myshopify.com/{{ missing }}', 'acme{% if x %}'].each do |value|
        invalid_configuration = configuration.deep_merge('inputs' => { 'shop_domain' => value })

        expect { install(configuration: invalid_configuration) }
          .to raise_error(described_class::InstallError, /Shopify store domain has an invalid value/), "expected #{value} to be rejected"
      end
    end

    it 'allows Liquid delimiters in secrets, which are only used in auth_config' do
      configuration['secrets']['access_token'] = 'shpat_{{abc{%def'

      expect(install.first.auth_config['key']).to eq('shpat_{{abc{%def')
    end

    it 'rejects values the manifest does not declare' do
      configuration['inputs']['region'] = 'us'

      expect { install }.to raise_error(described_class::InstallError, /Unknown inputs: region/)
    end

    it 'raises when the manifest cannot be fetched' do
      stub_request(:get, manifest_url).to_return(status: 404, body: 'Not Found')

      expect { install }.to raise_error(Captain::ToolsManifest::GithubSource::SourceError, /Could not fetch/)
    end

    it 'creates nothing when a tool fails validation' do
      configuration['inputs']['shop_domain'] = 'localhost'

      expect { install }.to raise_error(described_class::InstallError, /Get Order/)
      expect(assistant.custom_tools.count).to eq(0)
    end

    it 'creates nothing when the assistant would exceed the tool limit' do
      create_list(:captain_custom_tool, Captain::CustomTool::MAX_PER_ASSISTANT - 1, account: account, assistant: assistant)

      expect { install }.to raise_error(Captain::CustomTool::LimitExceededError)
      expect(assistant.custom_tools.count).to eq(Captain::CustomTool::MAX_PER_ASSISTANT - 1)
    end
  end
end
