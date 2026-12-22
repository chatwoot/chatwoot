#!/usr/bin/env ruby
# frozen_string_literal: true

# Build-time step for the on-prem image (see Dockerfile.onprem). Run ONLY inside the final build
# stage, after gems and assets are built, on the exact Ruby build that will run the image —
# RubyVM bytecode is tied to the Ruby version/platform it was compiled on, so compiling anywhere
# else (a different Ruby patch version, or a different libc/arch) produces bytecode the running
# image's `config/boot_obfuscation.rb` will reject at boot.
#
# For every .rb file under the given directories: compiles it to a sibling "<name>.rb.yarvc" with
# RubyVM::InstructionSequence, then overwrites the original file with a short notice. The app
# still runs against the bytecode (see config/boot_obfuscation.rb); what is left on disk is not
# runnable Ruby and carries no business logic.
#
# This is NOT encryption or real code protection: string and symbol literals and the overall
# control flow are fully recoverable from the bytecode with RubyVM::InstructionSequence#disasm or
# third-party YARV decompilers. It raises the bar from "open it in an editor" to "disassemble
# bytecode"; nothing more. The contract with the partner remains the real protection.
#
# Usage: ruby docker/obfuscate.rb app lib enterprise

require 'fileutils'

STUB = <<~RUBY
  # This file has been compiled to bytecode for this installation; the source was removed from
  # the image. See docker/obfuscate.rb in the vendor's repository.
RUBY

def obfuscate_file(path)
  iseq = RubyVM::InstructionSequence.compile_file(path)
  File.binwrite("#{path}.yarvc", iseq.to_binary)
  File.write(path, STUB)
  true
rescue SyntaxError, NotImplementedError, TypeError => e
  warn("[obfuscate] skipped #{path}: #{e.class}: #{e.message}")
  false
end

roots = ARGV
abort('usage: ruby docker/obfuscate.rb <dir> [<dir> ...]') if roots.empty?

total = compiled = 0
roots.each do |root|
  Dir.glob(File.join(root, '**', '*.rb')).each do |path|
    next if path.end_with?('.rb.yarvc') # never re-compile our own stub marker, just in case

    total += 1
    compiled += 1 if obfuscate_file(path)
  end
end

puts "[obfuscate] compiled #{compiled}/#{total} files under #{roots.join(', ')}"
exit(1) if compiled < total
