# Real loopback servers for specs that depend on when a connection fails, which WebMock cannot show because it never connects.
# Include in a group: WebMock is off, SafeFetch may reach loopback, and orders.test resolves to it.
module LoopbackServerHelpers
  extend ActiveSupport::Concern

  HOST = 'orders.test'.freeze
  NO_PROXY_ENV = { 'http_proxy' => nil, 'HTTP_PROXY' => nil, 'no_proxy' => nil, 'NO_PROXY' => nil }.freeze

  included do
    around do |example|
      WebMock.disable!
      with_modified_env('SAFE_FETCH_ALLOW_PRIVATE_NETWORK' => 'true', **NO_PROXY_ENV) { example.run }
    ensure
      WebMock.enable!
      # Threads first, so none can open a socket after the sockets are closed
      loopback_threads.each { |thread| thread.kill.join }
      loopback_sockets.each(&:close)
    end

    before do
      allow(Resolv).to receive(:getaddresses).with(HOST).and_return(['127.0.0.1'])
      # Net::HTTP skips a proxy for a host that resolves to loopback
      allow(IPSocket).to receive(:getaddress).with(HOST).and_raise(SocketError)
      stub_const('SafeFetch::RequestOptions::DEFAULTS', SafeFetch::RequestOptions::DEFAULTS.merge(read_timeout: 0.5))
      stub_const('OpenSSL::SSL::SSLContext::DEFAULT_CERT_STORE', OpenSSL::X509::Store.new.tap { |store| store.add_cert(certificate) })
    end
  end

  # Runs the block for each connection and returns the port
  def start_server
    server = TCPServer.new('127.0.0.1', 0)
    loopback_sockets << server
    loopback_threads << Thread.new do
      loop do
        socket = server.accept
        loopback_sockets << socket
        yield socket
      rescue OpenSSL::SSL::SSLError, SystemCallError, EOFError
        socket&.close
      end
    end
    server.addr[1]
  end

  # Yields the decrypted connection and the raw socket under it once a request arrives, and records the request line
  def start_https_server(requests)
    start_server do |socket|
      connection = accept_tls(socket)
      requests << connection.gets("\r\n\r\n").lines.first.strip
      yield connection, socket
    end
  end

  # Each connection takes the next reply: a string to send before closing, :hang, :reset, or :tunnel to reach the target
  def start_proxy(requests, *replies)
    port = start_server do |socket|
      connect_line = socket.gets("\r\n\r\n").lines.first.strip
      requests << connect_line
      case (reply = replies.shift)
      when :hang then next
      when :reset then reset(socket)
      when :tunnel then tunnel(socket, connect_line[/:(\d+) /, 1])
      else
        socket.write(reply)
        socket.close
      end
    end
    "http://127.0.0.1:#{port}"
  end

  def accept_tls(socket)
    context = OpenSSL::SSL::SSLContext.new
    context.add_certificate(certificate, private_key)
    OpenSSL::SSL::SSLSocket.new(socket, context).tap(&:accept)
  end

  def reset(socket)
    socket.setsockopt(Socket::SOL_SOCKET, Socket::SO_LINGER, [1, 0].pack('ii'))
    socket.close
  end

  private

  def loopback_threads
    @loopback_threads ||= []
  end

  def loopback_sockets
    @loopback_sockets ||= []
  end

  def tunnel(client, port)
    upstream = TCPSocket.new('127.0.0.1', port)
    loopback_sockets << upstream
    client.write("HTTP/1.1 200 OK\r\n\r\n")
    [[client, upstream], [upstream, client]].each do |source, target|
      loopback_threads << Thread.new do
        IO.copy_stream(source, target)
      rescue SystemCallError, IOError
        nil
      ensure
        target.close
      end
    end
  end

  def private_key
    @private_key ||= OpenSSL::PKey::EC.generate('prime256v1')
  end

  def certificate
    @certificate ||= OpenSSL::X509::Certificate.new.tap do |cert|
      cert.version = 2
      cert.serial = 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=#{HOST}")
      cert.public_key = private_key
      cert.not_before = 1.hour.ago
      cert.not_after = 1.hour.from_now
      cert.add_extension(OpenSSL::X509::ExtensionFactory.new.create_extension('subjectAltName', "DNS:#{HOST}"))
      cert.sign(private_key, 'SHA256')
    end
  end
end
