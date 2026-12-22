# frozen_string_literal: true

# Loads precompiled YARV bytecode (a sibling "<name>.rb.yarvc" file) in place of a .rb file's own
# source, when one exists next to it. Used only in the on-prem build: docker/obfuscate.rb compiles
# app/, lib/ and enterprise/ at image-build time (bytecode is tied to the exact Ruby build it was
# compiled on, so this only ever runs against bytecode produced by that same build) and overwrites
# each source file with a short notice; this file makes `require`/`require_relative`/Zeitwerk
# autoloading keep working against that bytecode, transparently and for every caller, because it
# hooks RubyVM::InstructionSequence.load_iseq — the same point CRuby itself uses to decide whether
# to read a file's source, and the same hook Bootsnap's own ISeq cache (loaded just before this) is
# built on. No .rb.yarvc files exist in a normal SaaS or development build, so load_iseq always
# falls through to `super` (Bootsnap's cache, or native parsing) and this file is a no-op there.
class << RubyVM::InstructionSequence
  prepend(Module.new do
    # `super` falls through to whatever was in the ancestor chain before this prepend (Bootsnap's
    # own ISeq cache, when config/boot.rb loaded it first as usual) and lets that decide, or
    # defaults to nil — CRuby's own signal to parse the file from source — when nothing is there
    # (a bare `ruby` process, a console session that loaded this file standalone, a future Ruby
    # version with a different boot order). Never raise NoMethodError('no superclass method') out
    # of a hook this early in boot: that would take down the whole process, obfuscated files or not.
    def load_iseq(path)
      path = path.to_s
      bytecode_path = "#{path}.yarvc"
      return (defined?(super) ? super : nil) unless path.end_with?('.rb') && File.exist?(bytecode_path)

      RubyVM::InstructionSequence.load_from_binary(File.binread(bytecode_path))
    rescue StandardError => e
      warn("[obfuscation] failed to load #{bytecode_path}, falling back to source: #{e.class}: #{e.message}")
      defined?(super) ? super : nil
    end
  end)
end
