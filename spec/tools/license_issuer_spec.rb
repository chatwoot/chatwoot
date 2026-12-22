require 'rails_helper'
require 'open3'
require 'tmpdir'

# End-to-end check of the vendor CLI: what it signs must be accepted by the app's verifier.
RSpec.describe 'tools/license-issuer/license_tool.rb' do # rubocop:disable RSpec/DescribeClass
  let(:tool) { Rails.root.join('tools/license-issuer/license_tool.rb').to_s }

  def run_tool(*)
    Open3.capture3(RbConfig.ruby, tool, *)
  end

  it 'generates a key pair, issues a license the app verifies, and inspects it' do
    Dir.mktmpdir do |dir|
      _out, _err, status = run_tool('keygen', '--out', dir)
      expect(status).to be_success
      expect(File.stat("#{dir}/ed25519_private.pem").mode & 0o777).to eq(0o600)

      license = "#{dir}/acme.lic"
      _out, _err, status = run_tool('issue', '--key', "#{dir}/ed25519_private.pem", '--customer', 'ACME', '--installation-id', 'inst_abc',
                                    '--plan', 'pro', '--months', '12', '--grace-days', '9', '--features', 'channel_website,reports',
                                    '--accounts', '2', '--agents', '10', '--inboxes', '5', '--messages', '1000',
                                    '--bind-domain', 'chat.acme.vn', '--out', license)
      expect(status).to be_success

      payload = Licensing::Installation::Token.verify(File.read(license), File.read("#{dir}/ed25519_public.pem"))
      expect(payload).to include('customer' => 'ACME', 'installation_id' => 'inst_abc', 'plan' => 'pro', 'grace_days' => 9,
                                 'features' => %w[channel_website reports], 'binding' => { 'domain' => 'chat.acme.vn' })
      expect(payload['limits']).to eq('accounts' => 2, 'agents' => 10, 'inboxes' => 5, 'messages' => 1000)
      expect(Time.iso8601(payload['expires_at']).to_date).to eq(Time.iso8601(payload['not_before']).to_date >> 12)

      out, _err, status = run_tool('inspect', '--pub', "#{dir}/ed25519_public.pem", license)
      expect(status).to be_success
      expect(out).to include('signature: VALID')
    end
  end

  it 'leaves unspecified limits unlimited and honours --not-before' do
    Dir.mktmpdir do |dir|
      run_tool('keygen', '--out', dir)
      start = '2026-01-31T00:00:00Z'
      _out, _err, status = run_tool('issue', '--key', "#{dir}/ed25519_private.pem", '--customer', 'C', '--installation-id', 'i',
                                    '--plan', 'p', '--months', '1', '--not-before', start, '--out', "#{dir}/l.lic")
      expect(status).to be_success
      payload = Licensing::Installation::Token.verify(File.read("#{dir}/l.lic"), File.read("#{dir}/ed25519_public.pem"))
      expect(payload['limits']).to eq('accounts' => nil, 'agents' => nil, 'inboxes' => nil, 'messages' => nil)
      expect(payload['not_before']).to eq(start)
      expect(payload['expires_at']).to eq('2026-02-28T00:00:00Z') # month arithmetic clamps to the last day
    end
  end

  it 'refuses to overwrite an existing private key and rejects missing arguments' do
    Dir.mktmpdir do |dir|
      run_tool('keygen', '--out', dir)
      _out, err, status = run_tool('keygen', '--out', dir)
      expect(status).not_to be_success
      expect(err).to include('refusing to overwrite')

      _out, err, status = run_tool('issue', '--key', "#{dir}/ed25519_private.pem")
      expect(status).not_to be_success
      expect(err).to include('missing --customer')
    end
  end

  it 'produces licenses that a different key cannot validate' do
    Dir.mktmpdir do |a|
      Dir.mktmpdir do |b|
        run_tool('keygen', '--out', a)
        run_tool('keygen', '--out', b)
        run_tool('issue', '--key', "#{a}/ed25519_private.pem", '--customer', 'C', '--installation-id', 'i', '--plan', 'p', '--months', '1',
                 '--out', "#{a}/l.lic")
        expect { Licensing::Installation::Token.verify(File.read("#{a}/l.lic"), File.read("#{b}/ed25519_public.pem")) }
          .to raise_error(Licensing::Installation::Token::Invalid)
      end
    end
  end
end
