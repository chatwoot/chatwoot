require 'rails_helper'

RSpec.describe SafeMailServer do
  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('mail.example.com').and_return(['2606:2800:220:1::1', '93.184.216.34'])
    allow(Resolv).to receive(:getaddresses).with('mixed.example.com').and_return(['93.184.216.34', '10.0.0.5'])
    allow(Resolv).to receive(:getaddresses).with('missing.example.com').and_return([])
  end

  describe '.resolve' do
    context 'when running on cloud' do
      before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true) }

      it 'returns the public addresses, IPv4 first' do
        expect(described_class.resolve('mail.example.com')).to eq(['93.184.216.34', '2606:2800:220:1::1'])
      end

      %w[127.0.0.1 10.1.2.3 172.16.0.1 192.168.1.1 169.254.169.254 100.64.0.1 0.0.0.0 224.0.0.1 ::1 fd00::1 fe80::1 ::ffff:127.0.0.1].each do |ip|
        it "rejects #{ip}" do
          expect { described_class.resolve(ip) }.to raise_error(SafeMailServer::DisallowedAddressError)
        end
      end

      it 'rejects a host when any resolved address is not public' do
        expect { described_class.resolve('mixed.example.com') }.to raise_error(SafeMailServer::DisallowedAddressError)
      end

      it 'rejects a host that does not resolve' do
        expect { described_class.resolve('missing.example.com') }.to raise_error(SafeMailServer::DisallowedAddressError)
      end
    end

    context 'when self-hosted' do
      before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false) }

      it 'returns the configured host unchanged' do
        expect(described_class.resolve('127.0.0.1')).to eq(['127.0.0.1'])
        expect(described_class.resolve('mail.internal')).to eq(['mail.internal'])
      end
    end
  end

  describe SafeMailServer::ImapClient do
    before { allow(Socket).to receive(:tcp).and_raise(Errno::ECONNREFUSED) }

    it 'connects to each resolved address in order on cloud' do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)

      expect { described_class.new('mail.example.com', port: 993, ssl: true) }.to raise_error(Errno::ECONNREFUSED)
      expect(Socket).to have_received(:tcp).with('93.184.216.34', 993, connect_timeout: anything).ordered
      expect(Socket).to have_received(:tcp).with('2606:2800:220:1::1', 993, connect_timeout: anything).ordered
      expect(Socket).to have_received(:tcp).twice
    end

    it 'does not connect to a private address on cloud' do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)

      expect { described_class.new('127.0.0.1', port: 143, ssl: false) }.to raise_error(SafeMailServer::DisallowedAddressError)
      expect(Socket).not_to have_received(:tcp)
    end

    it 'connects to a private address when self-hosted' do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false)

      expect { described_class.new('127.0.0.1', port: 143, ssl: false) }.to raise_error(Errno::ECONNREFUSED)
      expect(Socket).to have_received(:tcp).with('127.0.0.1', 143, connect_timeout: anything)
    end
  end

  describe SafeMailServer::Connection do
    let(:smtp) { Net::SMTP.new('mail.example.com', 587).extend(described_class) }

    before do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
      allow(Socket).to receive(:tcp).and_raise(Errno::ECONNREFUSED)
    end

    it 'connects smtp to the resolved address and keeps the hostname for tls' do
      expect { smtp.start }.to raise_error(Errno::ECONNREFUSED)
      expect(Socket).to have_received(:tcp).with('93.184.216.34', 587, nil, nil, connect_timeout: anything)
      expect(Socket).to have_received(:tcp).with('2606:2800:220:1::1', 587, nil, nil, connect_timeout: anything)
      expect(smtp.address).to eq('mail.example.com')
    end
  end
end
