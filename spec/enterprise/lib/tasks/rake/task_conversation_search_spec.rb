require 'rails_helper'

RSpec.describe Rake::Task do
  let(:events) { [] }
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
    allow(ConfigLoader).to receive(:new).and_return(instance_double(ConfigLoader, process: nil))
    allow(SearchIndexing::Conversations).to receive(:setup!) { events << :search }
    allow(Conversation).to receive(:search_index).and_return(instance_double(Searchkick::Index, name: 'conversation_setup_spec'))
    allow($stdout).to receive(:puts)
  end

  %w[db:migrate db:chatwoot_prepare].each do |task_name|
    it "keeps #{task_name} independent of OpenSearch availability" do
      allow(SearchIndexing::Conversations).to receive(:setup!).and_raise(Faraday::ConnectionFailed, 'OpenSearch unavailable')

      described_class[task_name].invoke

      expect(events).to eq([:migrate])
      expect(SearchIndexing::Conversations).not_to have_received(:setup!)
    end
  end

  it 'sets up the index only when the operator runs the explicit command' do
    described_class['search:setup_conversations'].invoke

    expect(events).to eq([:search])
  end

  it 'reports missing OpenSearch configuration before attempting setup' do
    allow(ChatwootApp).to receive(:advanced_search_allowed?).and_return(false)

    expect { described_class['search:setup_conversations'].invoke }
      .to raise_error(RuntimeError, 'Configure OpenSearch before setting up conversation search')
    expect(SearchIndexing::Conversations).not_to have_received(:setup!)
  end

  it 'reports setup failures to the operator' do
    allow(SearchIndexing::Conversations).to receive(:setup!).and_raise(Faraday::ConnectionFailed, 'OpenSearch unavailable')

    expect { described_class['search:setup_conversations'].invoke }.to raise_error(Faraday::ConnectionFailed, 'OpenSearch unavailable')
  end
end
