#!/usr/bin/env ruby
# frozen_string_literal: true

# Vendor-side license issuer. Standalone (stdlib only). KEEP THIS TOOL AND THE PRIVATE KEY OUTSIDE
# ANY CUSTOMER-FACING IMAGE (this folder is listed in .dockerignore).
#
#   ruby license_tool.rb keygen --out ./keys
#   ruby license_tool.rb issue --key keys/ed25519_private.pem --customer "ACME" \
#        --installation-id inst_xxx --plan pro --months 12 --grace-days 7 \
#        --features channel_website,channel_zalo_oa,reports --accounts 5 --agents 50 --inboxes 30 --messages 100000 \
#        [--bind-domain chat.acme.vn] [--bind-hostname h] [--bind-machine-id id] --out acme.lic
#   ruby license_tool.rb inspect --pub keys/ed25519_public.pem acme.lic
#
# Use `--features '*'` for every feature. Omit a limit flag for "unlimited".

require 'openssl'
require 'base64'
require 'json'
require 'time'
require 'optparse'
require 'securerandom'
require 'fileutils'

PREFIX = 'TKML1'

def b64(data) = Base64.urlsafe_encode64(data, padding: false)
def unb64(data) = Base64.urlsafe_decode64(data)

def keygen(opts)
  dir = opts.fetch(:out, '.')
  FileUtils.mkdir_p(dir)
  key = OpenSSL::PKey.generate_key('ED25519')
  priv = File.join(dir, 'ed25519_private.pem')
  pub = File.join(dir, 'ed25519_public.pem')
  abort "refusing to overwrite #{priv}" if File.exist?(priv)
  File.write(priv, key.private_to_pem, perm: 0o600)
  File.write(pub, key.public_to_pem)
  puts "private key: #{priv}  (back it up, never ship it)"
  puts "public key:  #{pub}  (copy to config/licensing/ed25519_public.pem in the on-prem build)"
end

def issue(opts)
  %i[key customer installation_id plan months].each { |k| abort "missing --#{k.to_s.tr('_', '-')}" unless opts[k] }
  key = OpenSSL::PKey.read(File.read(opts[:key]))
  now = Time.now.utc
  not_before = opts[:not_before] ? Time.iso8601(opts[:not_before]).utc : now
  expires_at = add_months(not_before, opts[:months].to_i)
  limits = { 'accounts' => opts[:accounts], 'agents' => opts[:agents], 'inboxes' => opts[:inboxes], 'messages' => opts[:messages] }
  payload = {
    'license_id' => opts[:license_id] || "lic_#{SecureRandom.hex(8)}", 'customer' => opts[:customer],
    'installation_id' => opts[:installation_id], 'plan' => opts[:plan],
    'features' => (opts[:features] || '').split(',').map(&:strip).reject(&:empty?),
    'limits' => limits, 'not_before' => not_before.iso8601, 'expires_at' => expires_at.iso8601,
    'grace_days' => opts.fetch(:grace_days, 7), 'issued_at' => now.iso8601
  }
  binding_opts = { 'domain' => opts[:bind_domain], 'hostname' => opts[:bind_hostname], 'machine_id' => opts[:bind_machine_id] }.compact
  payload['binding'] = binding_opts if binding_opts.any?

  body = "#{PREFIX}.#{b64(JSON.generate(payload))}"
  token = "#{body}.#{b64(key.sign(nil, body))}"
  if opts[:out]
    File.write(opts[:out], "#{token}\n")
    puts "written #{opts[:out]}"
  else
    puts token
  end
  warn JSON.pretty_generate(payload)
end

def add_months(time, months)
  date = time.to_date >> months
  Time.utc(date.year, date.month, date.day, time.hour, time.min, time.sec)
end

def inspect_license(opts, path)
  prefix, payload_b64, sig_b64 = File.read(path).strip.split('.', 3)
  abort 'malformed license' unless prefix == PREFIX
  if opts[:pub]
    ok = OpenSSL::PKey.read(File.read(opts[:pub])).verify(nil, unb64(sig_b64), "#{prefix}.#{payload_b64}")
    puts "signature: #{ok ? 'VALID' : 'INVALID'}"
  end
  puts JSON.pretty_generate(JSON.parse(unb64(payload_b64)))
end

command = ARGV.shift
opts = {}
parser = OptionParser.new do |o|
  o.on('--out PATH') { |v| opts[:out] = v }
  o.on('--key PATH') { |v| opts[:key] = v }
  o.on('--pub PATH') { |v| opts[:pub] = v }
  o.on('--customer NAME') { |v| opts[:customer] = v }
  o.on('--installation-id ID') { |v| opts[:installation_id] = v }
  o.on('--plan PLAN') { |v| opts[:plan] = v }
  o.on('--features LIST') { |v| opts[:features] = v }
  o.on('--months N', Integer) { |v| opts[:months] = v }
  o.on('--not-before ISO8601') { |v| opts[:not_before] = v }
  o.on('--grace-days N', Integer) { |v| opts[:grace_days] = v }
  o.on('--license-id ID') { |v| opts[:license_id] = v }
  o.on('--accounts N', Integer) { |v| opts[:accounts] = v }
  o.on('--agents N', Integer) { |v| opts[:agents] = v }
  o.on('--inboxes N', Integer) { |v| opts[:inboxes] = v }
  o.on('--messages N', Integer) { |v| opts[:messages] = v }
  o.on('--bind-domain D') { |v| opts[:bind_domain] = v }
  o.on('--bind-hostname H') { |v| opts[:bind_hostname] = v }
  o.on('--bind-machine-id M') { |v| opts[:bind_machine_id] = v }
end
parser.parse!

case command
when 'keygen' then keygen(opts)
when 'issue' then issue(opts)
when 'inspect' then inspect_license(opts, ARGV.fetch(0) { abort 'usage: inspect [--pub key] file' })
else abort parser.help + "\ncommands: keygen | issue | inspect"
end
