require 'rails_helper'

RSpec.describe Rake::Task do
  let(:events) { [] }
  let(:connection) { ActiveRecord::Base.connection }
  let(:database_config) { instance_double(ActiveRecord::DatabaseConfigurations::HashConfig, configuration_hash: {}) }

  around do |example|
    previous_application = Rake.application
    Rake.application = Rake::Application.new
    example.run
  ensure
    Rake.application = previous_application
  end

  before do
    described_class.define_task(:environment)
    described_class.define_task('db:load_config')
    described_class.define_task('db:migrate') { events << :migrate }
    described_class.define_task('db:setup') { events << :database_setup }
    described_class.define_task('db:seed') { events << :seed }
    load Rails.root.join('lib/tasks/db_enhancements.rake')
    load Rails.root.join('enterprise/lib/tasks/conversation_search.rake')

    allow(ChatwootApp).to receive(:advanced_search_allowed?).and_return(true)
    allow(ActiveRecord::Base.configurations).to receive(:configs_for).with(env_name: Rails.env).and_return([database_config])
    allow(ActiveRecord::Base).to receive(:establish_connection)
    allow(ActiveRecord::Tasks::DatabaseTasks).to receive(:load_schema_current) { events << :schema }
    allow(ConfigLoader).to receive(:new).and_return(instance_double(ConfigLoader, process: nil))
    allow(SearchIndexing::Conversations).to receive(:setup!) { events << :search }
    allow(Conversation).to receive(:search_index).and_return(instance_double(Searchkick::Index, name: 'conversation_setup_spec'))
    allow($stdout).to receive(:puts)
  end

  it 'sets up the search index after migrations' do
    described_class['db:migrate'].invoke

    expect(events).to eq(%i[migrate search])
  end

  it 'sets up the search index once when preparation invokes migrations' do
    described_class['db:chatwoot_prepare'].invoke

    expect(events).to eq(%i[migrate search])
  end

  it 'sets up the search index after loading a fresh schema' do
    allow(connection).to receive(:table_exists?).with('ar_internal_metadata').and_return(false)
    allow(connection).to receive(:table_exists?).with('installation_configs').and_return(true)

    described_class['db:chatwoot_prepare'].invoke

    expect(events).to eq(%i[schema seed migrate search])
  end

  it 'sets up the search index when preparation creates a missing database' do
    allow(connection).to receive(:table_exists?).with('ar_internal_metadata').and_raise(ActiveRecord::NoDatabaseError)

    described_class['db:chatwoot_prepare'].invoke

    expect(events).to eq(%i[database_setup search])
  end

  %w[db:migrate db:chatwoot_prepare].each do |task_name|
    it "skips search setup without OpenSearch during #{task_name}" do
      allow(ChatwootApp).to receive(:advanced_search_allowed?).and_call_original

      with_modified_env OPENSEARCH_URL: nil do
        described_class[task_name].invoke
      end

      expect(events).to eq([:migrate])
    end

    it "skips search setup in Community Edition during #{task_name}" do
      allow(ChatwootApp).to receive(:advanced_search_allowed?).and_call_original

      with_modified_env DISABLE_ENTERPRISE: 'true', OPENSEARCH_URL: 'http://localhost:9200' do
        described_class[task_name].invoke
      end

      expect(events).to eq([:migrate])
    end
  end

  it 'does not provision the index when database migration fails' do
    described_class['db:migrate'].actions.unshift(proc { raise ActiveRecord::StatementInvalid, 'migration failed' })

    expect { described_class['db:chatwoot_prepare'].invoke }.to raise_error(ActiveRecord::StatementInvalid, 'migration failed')
    expect(SearchIndexing::Conversations).not_to have_received(:setup!)
  end

  it 'reports an OpenSearch setup failure instead of completing preparation' do
    allow(SearchIndexing::Conversations).to receive(:setup!).and_raise(Faraday::ConnectionFailed, 'OpenSearch unavailable')

    expect { described_class['db:chatwoot_prepare'].invoke }.to raise_error(Faraday::ConnectionFailed, 'OpenSearch unavailable')
  end

  it 'can rerun preparation after an OpenSearch failure' do
    allow(SearchIndexing::Conversations).to receive(:setup!).and_raise(Faraday::ConnectionFailed)
    expect { described_class['db:chatwoot_prepare'].invoke }.to raise_error(Faraday::ConnectionFailed)
    described_class.tasks.each(&:reenable)
    allow(SearchIndexing::Conversations).to receive(:setup!) { events << :search }

    described_class['db:chatwoot_prepare'].invoke

    expect(events).to eq(%i[migrate migrate search])
  end

  it 'keeps the explicit setup command available for operators' do
    described_class['search:setup_conversations'].invoke

    expect(events).to eq([:search])
  end
end
