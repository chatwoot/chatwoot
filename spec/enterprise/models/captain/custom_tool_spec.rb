require 'rails_helper'

RSpec.describe Captain::CustomTool, type: :model do
  describe 'associations' do
    it { is_expected.to belong_to(:account) }
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:title) }
    it { is_expected.to validate_presence_of(:endpoint_url) }

    it {
      expect(subject).to define_enum_for(:http_method).with_values('GET' => 'GET', 'POST' => 'POST', 'PUT' => 'PUT', 'PATCH' => 'PATCH',
                                                                   'DELETE' => 'DELETE').backed_by_column_of_type(:string)
    }

    it {
      expect(subject).to define_enum_for(:auth_type).with_values('none' => 'none', 'bearer' => 'bearer', 'basic' => 'basic',
                                                                 'api_key' => 'api_key').backed_by_column_of_type(:string).with_prefix(:auth)
    }

    describe 'slug uniqueness' do
      let(:account) { create(:account) }
      let(:assistant) { create(:captain_assistant, account: account) }

      it 'validates uniqueness of slug scoped to assistant' do
        create(:captain_custom_tool, account: account, assistant: assistant, slug: 'custom_test_tool')
        duplicate = build(:captain_custom_tool, account: account, assistant: assistant, slug: 'custom_test_tool')

        expect(duplicate).not_to be_valid
        expect(duplicate.errors[:slug]).to include('has already been taken')
      end

      it 'allows same slug across different accounts' do
        account2 = create(:account)
        create(:captain_custom_tool, account: account, assistant: assistant, slug: 'custom_test_tool')
        different_account_tool = build(:captain_custom_tool, account: account2, slug: 'custom_test_tool')

        expect(different_account_tool).to be_valid
      end

      it 'allows same slug across assistants in the same account' do
        other_assistant = create(:captain_assistant, account: account)
        create(:captain_custom_tool, account: account, assistant: assistant, slug: 'custom_test_tool')
        other_assistant_tool = build(:captain_custom_tool, account: account, assistant: other_assistant, slug: 'custom_test_tool')

        expect(other_assistant_tool).to be_valid
      end
    end

    describe 'param_schema validation' do
      let(:account) { create(:account) }

      it 'is valid with proper param_schema' do
        tool = build(:captain_custom_tool, account: account, param_schema: [
                       { 'name' => 'order_id', 'type' => 'string', 'description' => 'Order ID', 'required' => true }
                     ])

        expect(tool).to be_valid
      end

      it 'is valid with empty param_schema' do
        tool = build(:captain_custom_tool, account: account, param_schema: [])

        expect(tool).to be_valid
      end

      it 'is invalid when param_schema is missing name' do
        tool = build(:captain_custom_tool, account: account, param_schema: [
                       { 'type' => 'string', 'description' => 'Order ID' }
                     ])

        expect(tool).not_to be_valid
      end

      it 'is invalid when param_schema is missing type' do
        tool = build(:captain_custom_tool, account: account, param_schema: [
                       { 'name' => 'order_id', 'description' => 'Order ID' }
                     ])

        expect(tool).not_to be_valid
      end

      it 'is invalid when param_schema is missing description' do
        tool = build(:captain_custom_tool, account: account, param_schema: [
                       { 'name' => 'order_id', 'type' => 'string' }
                     ])

        expect(tool).not_to be_valid
      end

      it 'is invalid with additional properties in param_schema' do
        tool = build(:captain_custom_tool, account: account, param_schema: [
                       { 'name' => 'order_id', 'type' => 'string', 'description' => 'Order ID', 'extra_field' => 'value' }
                     ])

        expect(tool).not_to be_valid
      end

      it 'is valid when required field is omitted (defaults to optional param)' do
        tool = build(:captain_custom_tool, account: account, param_schema: [
                       { 'name' => 'order_id', 'type' => 'string', 'description' => 'Order ID' }
                     ])

        expect(tool).to be_valid
      end
    end

    describe 'headers validation' do
      let(:account) { create(:account) }

      it 'defaults to empty headers' do
        expect(build(:captain_custom_tool, account: account).headers).to eq({})
      end

      it 'is valid with static headers' do
        tool = build(:captain_custom_tool, account: account, headers: { 'Accept' => 'application/json', 'X-Tenant-Id' => 'acme' })

        expect(tool).to be_valid
      end

      it 'allows non-standard header names without an X- prefix' do
        tool = build(:captain_custom_tool, account: account, headers: { 'cal-api-version' => '2024-08-13' })

        expect(tool).to be_valid
      end

      it 'is invalid when headers is not an object' do
        tool = build(:captain_custom_tool, account: account, headers: nil)

        expect(tool).not_to be_valid
        expect(tool.errors[:headers]).to be_present
      end

      it 'is invalid with an invalid header name' do
        tool = build(:captain_custom_tool, account: account, headers: { 'X Tenant' => 'acme' })

        expect(tool).not_to be_valid
        expect(tool.errors[:headers]).to be_present
      end

      it 'is invalid when a header value is not a string' do
        tool = build(:captain_custom_tool, account: account, headers: { 'X-Retries' => 3 })

        expect(tool).not_to be_valid
      end

      it 'is invalid when a header value contains a line break' do
        tool = build(:captain_custom_tool, account: account, headers: { 'X-Tenant' => "acme\r\nX-Injected: 1" })

        expect(tool).not_to be_valid
      end

      it 'is invalid with more than the maximum number of headers' do
        headers = (1..(Captain::CustomTool::MAX_HEADERS + 1)).to_h { |index| ["X-Header-#{index}", 'value'] }
        tool = build(:captain_custom_tool, account: account, headers: headers)

        expect(tool).not_to be_valid
      end

      it 'is invalid with header names that differ only by case' do
        tool = build(:captain_custom_tool, account: account, headers: { 'X-Tenant' => 'a', 'x-tenant' => 'b' })

        expect(tool).not_to be_valid
      end

      it 'is invalid with reserved headers regardless of case' do
        %w[authorization Host content-length content-type X-Chatwoot-Account-Id X-Chatwoot X-ChatwootToken].each do |name|
          tool = build(:captain_custom_tool, account: account, headers: { name => 'value' })

          expect(tool).not_to be_valid, "expected #{name} to be rejected"
        end
      end

      it 'is invalid when a header value is longer than 1 KiB' do
        tool = build(:captain_custom_tool, account: account, headers: { 'X-Tenant' => 'a' * 1025 })

        expect(tool).not_to be_valid
      end

      it 'is invalid when a header value contains a control character' do
        tool = build(:captain_custom_tool, account: account, headers: { 'X-Tenant' => "acme\u0000" })

        expect(tool).not_to be_valid
      end

      it 'is invalid when a header value contains a placeholder' do
        ['acme {{ order_id }}', '${{ secrets.token }}'].each do |value|
          tool = build(:captain_custom_tool, account: account, headers: { 'X-Tenant' => value })

          expect(tool).not_to be_valid, "expected #{value} to be rejected"
        end
      end
    end
  end

  describe 'auth_config validation' do
    let(:account) { create(:account) }

    it 'is valid with a proper API key header' do
      tool = build(:captain_custom_tool, account: account, auth_type: 'api_key', auth_config: { 'name' => 'X-API-Key', 'key' => 'secret' })

      expect(tool).to be_valid
    end

    it 'is invalid when the API key header name is not a valid header name' do
      tool = build(:captain_custom_tool, account: account, auth_type: 'api_key', auth_config: { 'name' => 'X API Key', 'key' => 'secret' })

      expect(tool).not_to be_valid
      expect(tool.errors[:auth_config]).to include('X API Key is not a valid header name')
    end

    it 'is invalid when the API key header name is one Chatwoot sets itself' do
      %w[X-Chatwoot-Account-Id x-chatwoot-custom X-Chatwoot X-ChatwootToken Content-Type host].each do |name|
        tool = build(:captain_custom_tool, account: account, auth_type: 'api_key', auth_config: { 'name' => name, 'key' => 'secret' })

        expect(tool).not_to be_valid, "expected #{name} to be rejected"
        expect(tool.errors[:auth_config]).to include("#{name} is managed by Chatwoot and cannot be set")
      end
    end

    it 'allows Authorization as the API key header name' do
      tool = build(:captain_custom_tool, account: account, auth_type: 'api_key', auth_config: { 'name' => 'Authorization', 'key' => 'Token secret' })

      expect(tool).to be_valid
    end

    it 'is invalid when a basic auth username contains a colon' do
      tool = build(:captain_custom_tool, account: account, auth_type: 'basic', auth_config: { 'username' => 'acme:ops', 'password' => 'secret' })

      expect(tool).not_to be_valid
      expect(tool.errors[:auth_config]).to be_present
    end

    it 'is invalid when a credential contains control characters' do
      tool = build(:captain_custom_tool, account: account, auth_type: 'bearer', auth_config: { 'token' => "secret\r\nX-Injected: 1" })

      expect(tool).not_to be_valid
      expect(tool.errors[:auth_config]).to be_present
    end
  end

  describe 'source_metadata validation' do
    let(:account) { create(:account) }
    let(:source_metadata) do
      {
        'source' => 'github',
        'repository' => 'chatwoot/support-tools',
        'path' => 'shopify',
        'tool_id' => 'get_order',
        'revision' => 'a' * 40,
        'version' => '1.2.0',
        'manifest_digest' => "sha256:#{'b' * 64}",
        'installation_id' => SecureRandom.uuid
      }
    end

    it 'is valid without source metadata' do
      expect(build(:captain_custom_tool, account: account, source_metadata: nil)).to be_valid
    end

    it 'is valid with complete GitHub source metadata' do
      expect(build(:captain_custom_tool, account: account, source_metadata: source_metadata)).to be_valid
    end

    it 'is invalid with an unsupported source' do
      tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata.merge('source' => 'gitlab'))

      expect(tool).not_to be_valid
    end

    it 'is invalid with an abbreviated revision' do
      tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata.merge('revision' => 'abc1234'))

      expect(tool).not_to be_valid
    end

    it 'is invalid when a field is missing' do
      tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata.except('tool_id'))

      expect(tool).not_to be_valid
    end

    it 'is invalid with unknown fields' do
      tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata.merge('category' => 'Commerce'))

      expect(tool).not_to be_valid
    end
  end

  describe 'settings' do
    let(:account) { create(:account) }

    it 'does not require email verification by default' do
      tool = create(:captain_custom_tool, account: account)

      expect(tool.settings).to eq({})
      expect(tool.requires_verified_customer?).to be(false)
    end

    it 'requires email verification when the setting is true' do
      tool = create(:captain_custom_tool, account: account, settings: { 'requires_email_verification' => true })

      expect(tool.reload.requires_verified_customer?).to be(true)
    end

    it 'does not require email verification when the setting is false' do
      tool = create(:captain_custom_tool, account: account, settings: { 'requires_email_verification' => false })

      expect(tool.requires_verified_customer?).to be(false)
    end

    it 'is invalid when the setting is not a boolean' do
      tool = build(:captain_custom_tool, account: account, settings: { 'requires_email_verification' => 'false' })

      expect(tool).not_to be_valid
    end

    it 'is invalid with unknown settings' do
      tool = build(:captain_custom_tool, account: account, settings: { 'require_verification' => true })

      expect(tool).not_to be_valid
    end
  end

  describe 'verified parameters' do
    let(:account) { create(:account) }
    let(:email_param) { { 'name' => 'email', 'type' => 'string', 'description' => 'Customer email', 'source' => 'verified.email' } }
    let(:order_param) { { 'name' => 'order_id', 'type' => 'string', 'description' => 'Order ID' } }

    it 'accepts the verified email as a source' do
      tool = build(:captain_custom_tool, account: account, param_schema: [email_param])

      expect(tool).to be_valid
      expect(tool.verified_email_param).to eq('email')
    end

    it 'is invalid when a parameter that takes a verified value is not a string' do
      tool = build(:captain_custom_tool, account: account, param_schema: [email_param.merge('type' => 'number')])

      expect(tool).not_to be_valid
    end

    it 'is invalid with an unknown source' do
      %w[verified.identifier verified.phone].each do |source|
        expect(build(:captain_custom_tool, account: account, param_schema: [email_param.merge('source' => source)])).not_to be_valid
      end
    end

    it 'is invalid with a source that is not text' do
      tool = build(:captain_custom_tool, account: account, param_schema: [email_param.merge('source' => true)])

      expect(tool).not_to be_valid
    end

    it 'requires email verification when a parameter takes the verified email' do
      tool = build(:captain_custom_tool, account: account, param_schema: [email_param])

      expect(tool.requires_verified_customer?).to be(true)
    end

    it 'requires email verification for a verified email parameter with a blank name' do
      tool = build(:captain_custom_tool, account: account, param_schema: [email_param.merge('name' => '')])

      expect(tool.requires_verified_customer?).to be(true)
    end

    it 'has no verified email parameter when every parameter comes from the model' do
      tool = build(:captain_custom_tool, account: account, param_schema: [order_param])

      expect(tool.verified_email_param).to be_nil
      expect(tool.requires_verified_customer?).to be(false)
    end
  end

  describe 'stored values' do
    let(:account) { create(:account) }
    let(:source_metadata) do
      { 'source' => 'github', 'repository' => 'chatwoot/tools', 'path' => 'stripe', 'tool_id' => 'find_customer', 'revision' => 'a' * 40,
        'version' => '1.0.0', 'manifest_digest' => "sha256:#{'b' * 64}", 'installation_id' => SecureRandom.uuid }
    end
    let(:email_param) { { 'name' => 'email', 'type' => 'string', 'description' => 'Email', 'source' => 'verified.email' } }
    let(:customer_param) { { 'name' => 'customer', 'type' => 'string', 'description' => 'Customer', 'source' => 'stored.customer_id' } }

    it 'accepts a manifest tool that stores values from a bound request' do
      tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata, param_schema: [email_param],
                                         stores: { 'customer_id' => 'data[*].id' })

      expect(tool).to be_valid
    end

    it 'accepts a manifest tool that takes a stored value' do
      tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata, param_schema: [customer_param])

      expect(tool).to be_valid
      expect(tool.stored_params).to eq([customer_param])
      expect(tool.requires_verified_customer?).to be(true)
    end

    it 'rejects stores on a tool that was not installed from a manifest' do
      tool = build(:captain_custom_tool, account: account, param_schema: [email_param], stores: { 'customer_id' => 'data[*].id' })

      expect(tool).not_to be_valid
    end

    it 'rejects a stored value parameter on a tool that was not installed from a manifest' do
      expect(build(:captain_custom_tool, account: account, param_schema: [customer_param])).not_to be_valid
    end

    it 'rejects stores on a tool that takes a value from the model' do
      search_param = { 'name' => 'query', 'type' => 'string', 'description' => 'Search' }
      tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata, param_schema: [email_param, search_param],
                                         stores: { 'customer_id' => 'data[*].id' })

      expect(tool).not_to be_valid
    end

    it 'rejects an invalid path or name' do
      [{ 'customer_id' => 'data[*' }, { 'Customer-ID' => 'data[*].id' }, { 'customer_id' => '' }].each do |stores|
        tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata, param_schema: [email_param], stores: stores)

        expect(tool).not_to be_valid, "expected #{stores} to be invalid"
      end
    end

    it 'rejects a stored source with an invalid name' do
      tool = build(:captain_custom_tool, account: account, source_metadata: source_metadata,
                                         param_schema: [customer_param.merge('source' => 'stored.Customer')])

      expect(tool).not_to be_valid
    end
  end

  describe 'guards' do
    let(:account) { create(:account) }
    let(:source_metadata) do
      { 'source' => 'github', 'repository' => 'chatwoot/tools', 'path' => 'payments', 'tool_id' => 'refund', 'revision' => 'a' * 40,
        'version' => '1.0.0', 'manifest_digest' => "sha256:#{'b' * 64}", 'installation_id' => SecureRandom.uuid }
    end
    let(:payment_param) { { 'name' => 'payment', 'type' => 'string', 'description' => 'Payment', 'source' => 'stored.payment_id' } }
    let(:guards) do
      { 'idempotency_header' => 'Idempotency-Key', 'settings' => %w[max_amount],
        'lookups' => { 'payment' => { 'url' => 'https://example.com/payments/{{ payment }}' } },
        'rules' => [{ 'check' => 'at_most', 'value' => 'payment.amount', 'limit' => 'max_amount', 'reason' => 'Too much.' }] }
    end
    let(:attributes) do
      { account: account, source_metadata: source_metadata, http_method: 'POST', endpoint_url: 'https://example.com/refunds',
        param_schema: [payment_param], guards: guards }
    end

    it 'accepts a catalog tool whose parameters all come from stored values, and starts with the limits unset' do
      tool = build(:captain_custom_tool, attributes)

      expect(tool).to be_valid
      expect(tool.guard_settings).to eq(%w[max_amount])
      expect(tool.requires_verified_customer?).to be(true)
    end

    it 'rejects guards on a tool that was not installed from the catalog' do
      expect(build(:captain_custom_tool, attributes.merge(source_metadata: nil))).not_to be_valid
    end

    it 'rejects guards on a tool that takes a value from the model' do
      model_param = { 'name' => 'payment', 'type' => 'string', 'description' => 'Payment' }

      expect(build(:captain_custom_tool, attributes.merge(param_schema: [model_param]))).not_to be_valid
    end

    it 'rejects a lookup on another origin, a rule with an unlisted limit, and a reserved idempotency header' do
      [
        guards.merge('lookups' => { 'payment' => { 'url' => 'https://attacker.example.net/{{ payment }}' } }),
        guards.merge('settings' => %w[other]),
        guards.merge('idempotency_header' => 'Authorization'),
        guards.merge('rules' => [guards['rules'].first.merge('check' => 'at_least')]),
        guards.merge('rules' => [guards['rules'].first.merge('value' => 'payment.[')])
      ].each do |invalid|
        expect(build(:captain_custom_tool, attributes.merge(guards: invalid))).not_to be_valid, "expected #{invalid} to be invalid"
      end
    end

    it 'accepts a whole number of 0 or more, or blank, for a declared limit' do
      [0, 4900, nil].each do |value|
        expect(build(:captain_custom_tool, attributes.merge(settings: { 'max_amount' => value }))).to be_valid
      end
    end

    it 'rejects a limit of the wrong type, and a limit the tool does not declare' do
      ['4900', -1, 49.5, true, [1], { 'a' => 1 }].each do |value|
        tool = build(:captain_custom_tool, attributes.merge(settings: { 'max_amount' => value }))

        expect(tool).not_to be_valid, "expected #{value.inspect} to be invalid"
        expect(tool.errors[:settings]).to include('max_amount must be a whole number of 0 or more')
      end
      expect(build(:captain_custom_tool, attributes.merge(guards: {}, param_schema: [], settings: { 'max_amount' => 1 }))).not_to be_valid
    end
  end

  describe 'scopes' do
    let(:account) { create(:account) }

    describe '.enabled' do
      it 'returns only enabled custom tools' do
        enabled_tool = create(:captain_custom_tool, account: account, enabled: true)
        disabled_tool = create(:captain_custom_tool, account: account, enabled: false)

        enabled_ids = described_class.enabled.pluck(:id)
        expect(enabled_ids).to include(enabled_tool.id)
        expect(enabled_ids).not_to include(disabled_tool.id)
      end
    end
  end

  describe '#enabled_scenarios_count' do
    let(:account) { create(:account) }
    let(:assistant) { create(:captain_assistant, account: account) }
    let(:other_assistant) { create(:captain_assistant, account: account) }

    it 'counts only scenarios of its own assistant' do
      tool = create(:captain_custom_tool, account: account, assistant: assistant, slug: 'custom_fetch-order')
      create(:captain_custom_tool, account: account, assistant: other_assistant, slug: 'custom_fetch-order')
      [assistant, other_assistant].each do |scenario_assistant|
        create(:captain_scenario, account: account, assistant: scenario_assistant,
                                  instruction: 'Use [@Fetch Order](tool://custom_fetch-order)')
      end

      expect(tool.enabled_scenarios_count).to eq(1)
    end
  end

  describe 'slug generation' do
    let(:account) { create(:account) }
    let(:assistant) { create(:captain_assistant, account: account) }

    it 'generates slug from title on creation' do
      tool = create(:captain_custom_tool, account: account, assistant: assistant, title: 'Fetch Order Status')

      expect(tool.slug).to eq('custom_fetch_order_status')
    end

    it 'adds custom_ prefix to generated slug' do
      tool = create(:captain_custom_tool, account: account, assistant: assistant, title: 'My Tool')

      expect(tool.slug).to start_with('custom_')
    end

    it 'does not override manually set slug' do
      tool = create(:captain_custom_tool, account: account, assistant: assistant, title: 'Test Tool', slug: 'custom_manual_slug')

      expect(tool.slug).to eq('custom_manual_slug')
    end

    it 'handles slug collisions by appending random suffix' do
      create(:captain_custom_tool, account: account, assistant: assistant, title: 'Test Tool', slug: 'custom_test_tool')
      tool2 = create(:captain_custom_tool, account: account, assistant: assistant, title: 'Test Tool')

      expect(tool2.slug).to match(/^custom_test_tool_[a-z0-9]{6}$/)
    end

    it 'handles multiple slug collisions' do
      create(:captain_custom_tool, account: account, assistant: assistant, title: 'Test Tool', slug: 'custom_test_tool')
      create(:captain_custom_tool, account: account, assistant: assistant, title: 'Test Tool', slug: 'custom_test_tool_abc123')
      tool3 = create(:captain_custom_tool, account: account, assistant: assistant, title: 'Test Tool')

      expect(tool3.slug).to match(/^custom_test_tool_[a-z0-9]{6}$/)
      expect(tool3.slug).not_to eq('custom_test_tool')
      expect(tool3.slug).not_to eq('custom_test_tool_abc123')
    end

    it 'does not generate slug when title is blank' do
      tool = build(:captain_custom_tool, account: account, assistant: assistant, title: nil)

      expect(tool).not_to be_valid
      expect(tool.errors[:title]).to include("can't be blank")
    end

    it 'parameterizes title correctly' do
      tool = create(:captain_custom_tool, account: account, assistant: assistant, title: 'Fetch Order Status & Details!')

      expect(tool.slug).to eq('custom_fetch_order_status_details')
    end
  end

  describe 'factory' do
    it 'creates a valid custom tool with default attributes' do
      tool = create(:captain_custom_tool)

      expect(tool).to be_valid
      expect(tool.title).to be_present
      expect(tool.slug).to be_present
      expect(tool.endpoint_url).to be_present
      expect(tool.http_method).to eq('GET')
      expect(tool.auth_type).to eq('none')
      expect(tool.enabled).to be true
    end

    it 'creates valid tool with POST trait' do
      tool = create(:captain_custom_tool, :with_post)

      expect(tool.http_method).to eq('POST')
      expect(tool.request_template).to be_present
    end

    it 'creates valid tool with bearer auth trait' do
      tool = create(:captain_custom_tool, :with_bearer_auth)

      expect(tool.auth_type).to eq('bearer')
      expect(tool.auth_config['token']).to eq('test_bearer_token_123')
    end

    it 'creates valid tool with basic auth trait' do
      tool = create(:captain_custom_tool, :with_basic_auth)

      expect(tool.auth_type).to eq('basic')
      expect(tool.auth_config['username']).to eq('test_user')
      expect(tool.auth_config['password']).to eq('test_pass')
    end

    it 'creates valid tool with api key trait' do
      tool = create(:captain_custom_tool, :with_api_key)

      expect(tool.auth_type).to eq('api_key')
      expect(tool.auth_config['key']).to eq('test_api_key')
      expect(tool.auth_config['name']).to eq('X-API-Key')
    end
  end

  describe 'Toolable concern' do
    let(:account) { create(:account) }

    describe '#build_request_url' do
      it 'returns static URL when no template variables present' do
        tool = create(:captain_custom_tool, account: account, endpoint_url: 'https://api.example.com/orders')

        expect(tool.build_request_url({})).to eq('https://api.example.com/orders')
      end

      it 'renders URL template with params' do
        tool = create(:captain_custom_tool, account: account, endpoint_url: 'https://api.example.com/orders/{{ order_id }}')

        expect(tool.build_request_url({ order_id: '12345' })).to eq('https://api.example.com/orders/12345')
      end

      it 'accepts Liquid tags in the endpoint and renders them when called' do
        tool = create(:captain_custom_tool, account: account,
                                            endpoint_url: '{% assign kind = kind | downcase %}https://api.example.com/{{ kind }}/{{ id }}')

        expect(tool.build_request_url({ kind: 'Orders', id: '7' })).to eq('https://api.example.com/orders/7')
      end

      it 'renders an endpoint that only uses Liquid tags' do
        tool = create(:captain_custom_tool, account: account,
                                            endpoint_url: 'https://api.example.com/{% if verbose %}details{% else %}summary{% endif %}')

        expect(tool.build_request_url({ verbose: true })).to eq('https://api.example.com/details')
      end

      it 'still checks the URL around Liquid tags' do
        tool = build(:captain_custom_tool, account: account, endpoint_url: '{% if id %}http://api.example.com/{{ id }}{% endif %}')

        expect(tool).not_to be_valid
        expect(tool.errors[:endpoint_url]).to include('must use HTTPS protocol')
      end

      it 'handles multiple template variables' do
        tool = create(:captain_custom_tool, account: account,
                                            endpoint_url: 'https://api.example.com/{{ resource }}/{{ id }}?details={{ show_details }}')

        result = tool.build_request_url({ resource: 'orders', id: '123', show_details: 'true' })
        expect(result).to eq('https://api.example.com/orders/123?details=true')
      end
    end

    describe '#build_request_body' do
      it 'returns nil when request_template is blank' do
        tool = create(:captain_custom_tool, account: account, request_template: nil)

        expect(tool.build_request_body({})).to be_nil
      end

      it 'renders request body template with params' do
        tool = create(:captain_custom_tool, account: account,
                                            request_template: '{ "order_id": "{{ order_id }}", "source": "chatwoot" }')

        result = tool.build_request_body({ order_id: '12345' })
        expect(result).to eq('{ "order_id": "12345", "source": "chatwoot" }')
      end

      it 'skips optional params the model did not send' do
        tool = create(:captain_custom_tool, account: account,
                                            request_template: '{ "order_id": "{{ order_id }}"{% if note %}, "note": "{{ note }}"{% endif %} }')

        expect(tool.build_request_body({ order_id: '12345' })).to eq('{ "order_id": "12345" }')
      end

      it 'raises on invalid Liquid syntax' do
        tool = build(:captain_custom_tool, account: account, request_template: '{ "order_id": "{{ order_id | }}" }')

        expect { tool.build_request_body({ order_id: '12345' }) }.to raise_error(/Template rendering failed/)
      end
    end

    describe '#build_auth_headers' do
      it 'returns empty hash for none auth type' do
        tool = create(:captain_custom_tool, account: account, auth_type: 'none')

        expect(tool.build_auth_headers).to eq({})
      end

      it 'returns bearer token header' do
        tool = create(:captain_custom_tool, :with_bearer_auth, account: account)

        expect(tool.build_auth_headers).to eq({ 'Authorization' => 'Bearer test_bearer_token_123' })
      end

      it 'returns API key header' do
        tool = create(:captain_custom_tool, :with_api_key, account: account)

        expect(tool.build_auth_headers).to eq({ 'X-API-Key' => 'test_api_key' })
      end

      it 'returns empty hash for basic auth' do
        tool = create(:captain_custom_tool, :with_basic_auth, account: account)

        expect(tool.build_auth_headers).to eq({})
      end
    end

    describe '#build_basic_auth_credentials' do
      it 'returns nil for non-basic auth types' do
        tool = create(:captain_custom_tool, account: account, auth_type: 'none')

        expect(tool.build_basic_auth_credentials).to be_nil
      end

      it 'returns username and password array for basic auth' do
        tool = create(:captain_custom_tool, :with_basic_auth, account: account)

        expect(tool.build_basic_auth_credentials).to eq(%w[test_user test_pass])
      end
    end

    describe '#format_response' do
      it 'returns raw response when no response_template' do
        tool = create(:captain_custom_tool, account: account, response_template: nil)

        expect(tool.format_response('raw response')).to eq('raw response')
      end

      it 'renders response template with JSON response' do
        tool = create(:captain_custom_tool, account: account,
                                            response_template: 'Order status: {{ response.status }}')
        raw_response = '{"status": "shipped", "tracking": "123ABC"}'

        result = tool.format_response(raw_response)
        expect(result).to eq('Order status: shipped')
      end

      it 'handles response template with multiple fields' do
        tool = create(:captain_custom_tool, account: account,
                                            response_template: 'Order {{ response.id }} is {{ response.status }}. Tracking: {{ response.tracking }}')
        raw_response = '{"id": "12345", "status": "delivered", "tracking": "ABC123"}'

        result = tool.format_response(raw_response)
        expect(result).to eq('Order 12345 is delivered. Tracking: ABC123')
      end

      it 'handles non-JSON response' do
        tool = create(:captain_custom_tool, account: account,
                                            response_template: 'Response: {{ response }}')
        raw_response = 'plain text response'

        result = tool.format_response(raw_response)
        expect(result).to eq('Response: plain text response')
      end

      it 'branches on optional response fields' do
        template = '{% if response.error %}Failed: {{ response.error }}{% else %}Status: {{ response.status }}{% endif %}'
        tool = create(:captain_custom_tool, account: account, response_template: template)

        expect(tool.format_response('{"status": "shipped"}')).to eq('Status: shipped')
        expect(tool.format_response('{"error": "not found"}')).to eq('Failed: not found')
      end

      it 'falls back to defaults for missing response fields' do
        tool = create(:captain_custom_tool, account: account,
                                            response_template: 'Tracking: {{ response.tracking | default: "not available" }}')

        expect(tool.format_response('{"status": "shipped"}')).to eq('Tracking: not available')
      end
    end

    describe '#build_metadata_headers' do
      let(:tool) { create(:captain_custom_tool, account: account, slug: 'custom_test_tool') }
      let(:conversation) { create(:conversation, account: account) }
      let(:contact) { conversation.contact }

      let(:state) do
        {
          account_id: account.id,
          assistant_id: 123,
          conversation: {
            id: conversation.id,
            display_id: conversation.display_id
          },
          contact_inbox: {
            id: conversation.contact_inbox.id,
            hmac_verified: conversation.contact_inbox.hmac_verified
          },
          contact: {
            id: contact.id,
            email: contact.email,
            phone_number: contact.phone_number
          }
        }
      end

      it 'includes account and assistant metadata' do
        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Account-Id']).to eq(account.id.to_s)
        expect(headers['X-Chatwoot-Assistant-Id']).to eq('123')
      end

      it 'includes tool slug' do
        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Tool-Slug']).to eq('custom_test_tool')
      end

      it 'includes conversation metadata when present' do
        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Conversation-Id']).to eq(conversation.id.to_s)
        expect(headers['X-Chatwoot-Conversation-Display-Id']).to eq(conversation.display_id.to_s)
      end

      it 'includes contact metadata when present' do
        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Contact-Id']).to eq(contact.id.to_s)
        expect(headers['X-Chatwoot-Contact-Email']).to eq(contact.email)
      end

      it 'includes contact inbox verification metadata when present' do
        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Contact-Inbox-Id']).to eq(conversation.contact_inbox.id.to_s)
        expect(headers['X-Chatwoot-Contact-Inbox-Verified']).to eq(conversation.contact_inbox.hmac_verified.to_s)
      end

      it 'handles missing conversation gracefully' do
        state[:conversation] = nil

        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Conversation-Id']).to be_nil
        expect(headers['X-Chatwoot-Conversation-Display-Id']).to be_nil
        expect(headers['X-Chatwoot-Account-Id']).to eq(account.id.to_s)
      end

      it 'handles missing contact gracefully' do
        state[:contact] = nil

        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Contact-Id']).to be_nil
        expect(headers['X-Chatwoot-Contact-Email']).to be_nil
        expect(headers['X-Chatwoot-Account-Id']).to eq(account.id.to_s)
      end

      it 'handles missing contact inbox gracefully' do
        state[:contact_inbox] = nil

        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Contact-Inbox-Id']).to be_nil
        expect(headers['X-Chatwoot-Contact-Inbox-Verified']).to eq('false')
      end

      it 'handles empty state' do
        headers = tool.build_metadata_headers({})

        expect(headers).to be_a(Hash)
        expect(headers['X-Chatwoot-Tool-Slug']).to eq('custom_test_tool')
        expect(headers['X-Chatwoot-Contact-Inbox-Verified']).to eq('false')
      end

      it 'omits contact email header when email is blank' do
        state[:contact][:email] = ''

        headers = tool.build_metadata_headers(state)

        expect(headers).not_to have_key('X-Chatwoot-Contact-Email')
      end

      it 'omits contact phone header when phone number is blank' do
        state[:contact][:phone_number] = ''

        headers = tool.build_metadata_headers(state)

        expect(headers).not_to have_key('X-Chatwoot-Contact-Phone')
      end

      it 'includes contact inbox verified header when false' do
        state[:contact_inbox][:hmac_verified] = false

        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Contact-Inbox-Verified']).to eq('false')
      end

      it 'defaults contact inbox verified header to false when value is nil' do
        state[:contact_inbox][:hmac_verified] = nil

        headers = tool.build_metadata_headers(state)

        expect(headers['X-Chatwoot-Contact-Inbox-Verified']).to eq('false')
      end
    end

    describe '#to_tool_metadata' do
      it 'returns tool metadata hash with custom flag' do
        tool = create(:captain_custom_tool, account: account,
                                            slug: 'custom_test-tool',
                                            title: 'Test Tool',
                                            description: 'A test tool')

        metadata = tool.to_tool_metadata
        expect(metadata).to eq({
                                 id: 'custom_test-tool',
                                 title: 'Test Tool',
                                 description: 'A test tool',
                                 custom: true
                               })
      end
    end

    describe '#tool' do
      let(:assistant) { create(:captain_assistant, account: account) }

      it 'returns HttpTool instance' do
        tool = create(:captain_custom_tool, account: account)

        tool_instance = tool.tool(assistant)
        expect(tool_instance).to be_a(Captain::Tools::HttpTool)
      end

      it 'sets description on the tool class' do
        tool = create(:captain_custom_tool, account: account, description: 'Fetches order data')

        tool_instance = tool.tool(assistant)
        expect(tool_instance.description).to eq('Fetches order data')
      end

      it 'sets parameters on the tool class' do
        tool = create(:captain_custom_tool, :with_params, account: account)

        tool_instance = tool.tool(assistant)
        params = tool_instance.class.declared_parameters

        expect(params.keys).to contain_exactly(:order_id, :include_details)
        expect(params[:order_id].name).to eq(:order_id)
        expect(params[:order_id].type).to eq('string')
        expect(params[:order_id].description).to eq('The order ID')
        expect(params[:order_id].required).to be true

        expect(params[:include_details].name).to eq(:include_details)
        expect(params[:include_details].required).to be false
      end

      context 'when a parameter takes a verified value' do
        let(:bound_tool) do
          create(:captain_custom_tool, account: account, param_schema: [
                   { 'name' => 'email', 'type' => 'string', 'description' => 'Customer email', 'source' => 'verified.email', 'required' => false },
                   { 'name' => 'order_id', 'type' => 'string', 'description' => 'Order ID' }
                 ])
        end

        it 'hides the parameter from the model in a customer conversation' do
          expect(bound_tool.tool(assistant).class.declared_parameters.keys).to contain_exactly(:order_id)
        end

        it 'shows a stored value parameter to the model in a customer conversation' do
          bound_tool.update!(source_metadata: { 'source' => 'github', 'repository' => 'chatwoot/tools', 'path' => 'stripe', 'tool_id' => 'list',
                                                'revision' => 'a' * 40, 'version' => '1.0.0', 'manifest_digest' => "sha256:#{'b' * 64}",
                                                'installation_id' => SecureRandom.uuid },
                             param_schema: [{ 'name' => 'customer', 'type' => 'string', 'description' => 'Customer',
                                              'source' => 'stored.customer_id' }])

          expect(bound_tool.tool(assistant).class.declared_parameters.keys).to contain_exactly(:customer)
        end

        it 'shows the parameter as required to a tool class where the model fills verified values' do
          model_filled_class = Class.new(Captain::Tools::HttpTool) { def self.model_fills_verified_values? = true }

          params = bound_tool.tool(assistant, base_class: model_filled_class).class.declared_parameters

          expect(params.keys).to contain_exactly(:email, :order_id)
          expect(params[:email].required).to be true
        end
      end

      it 'works with empty param_schema' do
        tool = create(:captain_custom_tool, account: account, param_schema: [])

        tool_instance = tool.tool(assistant)
        expect(tool_instance.class.declared_parameters).to be_empty
      end
    end
  end

  describe 'audit logs' do
    let(:account) { create(:account) }
    let(:tool) { create(:captain_custom_tool, account: account) }

    it 'records a change to the settings or the enabled state, and never the credentials' do
      tool.update!(settings: { 'requires_email_verification' => true }, enabled: false)
      tool.update!(auth_type: 'bearer', auth_config: { 'token' => 'secret' })

      audits = Audited::Audit.where(auditable: tool)
      expect(audits.count).to eq(1)
      expect(audits.first.audited_changes.keys).to contain_exactly('settings', 'enabled')
      expect(account.associated_audits.ids).to include(audits.first.id)
    end
  end
end
