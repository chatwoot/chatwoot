require 'rails_helper'
require 'tmpdir'
require 'open3'

# Exercises config/boot_obfuscation.rb and docker/obfuscate.rb together, end to end, in a fresh
# Ruby process (not this one — the hook patches RubyVM::InstructionSequence process-globally, and
# this spec process already booted without it). Skipped if docker/obfuscate.rb was stripped from
# this checkout (the on-prem image deletes it after compiling, see Dockerfile.onprem).
RSpec.describe 'on-prem bytecode obfuscation' do
  let(:obfuscate_script) { Rails.root.join('docker/obfuscate.rb') }
  let(:hook) { Rails.root.join('config/boot_obfuscation.rb') }

  before { skip 'docker/obfuscate.rb is not present in this build' unless File.exist?(obfuscate_script) }

  def run_ruby(code)
    Open3.capture3(RbConfig.ruby, '-e', code)
  end

  it 'compiles a file to bytecode and replaces its source with a non-runnable notice' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'greeter.rb')
      File.write(path, "module Greeter\n  def self.hi\n    'hello from source'\n  end\nend\n")

      _out, err, status = Open3.capture3(RbConfig.ruby, obfuscate_script.to_s, dir)
      expect(status).to be_success, err

      expect(File.exist?("#{path}.yarvc")).to be(true)
      expect(File.read(path)).not_to include('hello from source')
      expect { RubyVM::InstructionSequence.compile(File.read(path)) }.not_to raise_error # stub is valid (harmless) Ruby
    end
  end

  it 'runs the app from bytecode alone — the source on disk is not valid Ruby and is never read' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'greeter.rb')
      File.write(path, "module Greeter\n  def self.hi\n    'hello from source'\n  end\nend\n")
      system(RbConfig.ruby, obfuscate_script.to_s, dir, exception: true)
      File.write(path, 'this is not valid ruby !!! $$$ ###') # prove the hook never parses this

      out, err, status = run_ruby(<<~RUBY)
        require '#{hook}'
        require '#{path}'
        puts Greeter.hi
      RUBY
      expect(status).to be_success, err
      expect(out.strip).to eq('hello from source')
    end
  end

  it 'falls through to normal source loading for a file with no bytecode sibling (SaaS/dev builds)' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'greeter.rb')
      File.write(path, "module Greeter\n  def self.hi\n    'plain source, no bytecode'\n  end\nend\n")

      out, err, status = run_ruby(<<~RUBY)
        require '#{hook}'
        require '#{path}'
        puts Greeter.hi
      RUBY
      expect(status).to be_success, err
      expect(out.strip).to eq('plain source, no bytecode')
    end
  end

  it 'falls back to the real source if the bytecode is corrupt, instead of crashing the boot' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'greeter.rb')
      source = "module Greeter\n  def self.hi\n    'hello from fallback source'\n  end\nend\n"
      File.write(path, source)
      system(RbConfig.ruby, obfuscate_script.to_s, dir, exception: true)
      File.binwrite("#{path}.yarvc", 'not a real bytecode file')
      File.write(path, source) # the real app also keeps the stub; here we restore real source to prove the fallback path

      out, err, status = run_ruby(<<~RUBY)
        require '#{hook}'
        require '#{path}'
        puts Greeter.hi
      RUBY
      expect(status).to be_success, err
      expect(out.strip).to eq('hello from fallback source')
      expect(err).to include('failed to load')
    end
  end
end
