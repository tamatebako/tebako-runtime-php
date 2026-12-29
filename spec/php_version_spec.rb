# frozen_string_literal: true

# Copyright (c) 2026 [Ribose Inc](https://www.ribose.com).
# All rights reserved.
# This file is a part of tamatebako
#
# Redistribution and use in source and binary forms, with or without
# modification, are permitted provided that the following conditions
# are met:
# 1. Redistributions of source code must retain the above copyright
#    notice, this list of conditions and the following disclaimer.
# 2. Redistributions in binary form must reproduce the above copyright
#    notice, this list of conditions and the following disclaimer in the
#    documentation and/or other materials provided with the distribution.
#
# THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
# ``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED
# TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
# PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDERS OR CONTRIBUTORS
# BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
# CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
# SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
# INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
# CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
# ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
# POSSIBILITY OF SUCH DAMAGE.

require "spec_helper"

RSpec.describe TebakoPhpBuilder::PhpVersion do
  it "parses a plain x.y.z line" do
    line = described_class.new("8.4.29")
    expect(line.base_version).to eq("8.4.29")
    expect(line.flavor).to be_nil
    expect(line.jit?).to be(false)
    expect(line.abi_line).to eq("8.4")
  end

  it "parses the -jit flavor suffix" do
    line = described_class.new("8.4.29-jit")
    expect(line.php_version).to eq("8.4.29-jit")
    expect(line.base_version).to eq("8.4.29")
    expect(line.flavor).to eq(TebakoPhpBuilder::PhpVersion::FLAVOR_JIT)
    expect(line.jit?).to be(true)
    expect(line.abi_line).to eq("8.4")
  end

  it "owns the line grammar shared with the schema and the release gem" do
    grammar = Regexp.new("\\A#{described_class::LINE_GRAMMAR_SOURCE}\\z")
    expect(grammar).to match("8.4.29")
    expect(grammar).to match("8.4.29-jit")
    expect(grammar).not_to match("8.4.29-zts")
    expect(grammar).not_to match("8.4")
  end

  it "splits the 8.4 and 8.5+ OPcache shapes (shared extension vs built in)" do
    expect(described_class.new("8.4.29").opcache_builtin?).to be(false)
    expect(described_class.new("8.4.29-jit").opcache_builtin?).to be(false)
    expect(described_class.new("8.5.14").opcache_builtin?).to be(true)
    expect(described_class.new("8.6.1-jit").opcache_builtin?).to be(true)
  end

  it "rejects a malformed line with the named grammar error (109)" do
    expect { described_class.new("8.4") }.to raise_error(TebakoPhpBuilder::Error) do |error|
      expect(error.error_code).to eq(109)
      expect(error.message).to include("x.y.z or x.y.z-jit")
    end
  end

  it "rejects a -jit line below the PHP 8.0 JIT floor (109)" do
    expect { described_class.new("7.4.33-jit") }.to raise_error(TebakoPhpBuilder::Error) do |error|
      expect(error.error_code).to eq(109)
      expect(error.message).to include(">= 8.0")
    end
  end
end
