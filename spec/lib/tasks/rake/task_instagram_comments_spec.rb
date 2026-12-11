require 'rake'
require 'rails_helper'

RSpec.describe Rake::Task do
  describe 'instagram:resubscribe_comments' do
    subject(:task) { described_class['instagram:resubscribe_comments'] }

    let!(:channel) { create(:channel_instagram) }
    let(:messaging_fields) { %w[messages message_reactions messaging_seen] }

    def stub_subscription(fields, success:)
      stub_request(:post, "#{channel.base_uri}/#{channel.instagram_id}/subscribed_apps")
        .with(query: { access_token: channel.access_token, subscribed_fields: fields })
        .to_return(status: 200, body: { success: success }.to_json, headers: { 'Content-Type' => 'application/json' })
    end

    before do
      task.reenable
      WebMock::RequestRegistry.instance.reset!
    end

    it 'refuses to run while Instagram comments are disabled' do
      GlobalConfig.clear_cache

      expect { task.invoke }.to raise_error(SystemExit).and output(/ENABLE_INSTAGRAM_CHANNEL_COMMENTS/).to_stderr
    end

    context 'when Instagram comments are enabled' do
      around { |example| with_instagram_comments_enabled { example.run } }

      it 'reports channels subscribed to comments' do
        stub_subscription(messaging_fields + %w[comments], success: true)

        expect { task.invoke }.to output(/Subscribed to comments: 1 channel/).to_stdout
        expect(channel.reload.reauthorization_required?).to be false
      end

      it 'reports channels that need reconnection without disabling their direct messages' do
        stub_subscription(messaging_fields + %w[comments], success: false)
        messaging = stub_subscription(messaging_fields, success: true)

        expected_report = /Subscribed to comments: 0 channel.*Need reconnection to receive comments: 1 channel\(s\) \[#{channel.id}\]/m
        expect { task.invoke }.to output(expected_report).to_stdout
        expect(messaging).to have_been_requested.once
        expect(channel.reload.reauthorization_required?).to be false
      end

      it 'skips channels that already require reauthorization' do
        channel.prompt_reauthorization!

        expect { task.invoke }.to output(/Subscribed to comments: 0 channel.*Need reconnection to receive comments: 0 channel/m).to_stdout
      end
    end
  end
end
