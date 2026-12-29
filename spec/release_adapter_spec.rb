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

require "tebako_release"
$LOAD_PATH.unshift(File.join(REPO_ROOT, "scripts"))
require "release_adapter"

RSpec.describe PhpReleaseAdapter do
  subject(:adapter) { described_class.new }

  it "declares jit on a -jit flavor line" do
    expect(adapter.capabilities(version: "8.4.29-jit", platform_id: "linux-gnu-x86_64")).to eq(["jit"])
  end

  it "never declares jit on a plain line" do
    expect(adapter.capabilities(version: "8.4.29", platform_id: "linux-gnu-x86_64")).to eq([])
  end

  it "keeps the musl capability on musl legs alongside jit" do
    expect(adapter.capabilities(version: "8.4.29", platform_id: "linux-musl-x86_64")).to eq(["musl"])
    expect(adapter.capabilities(version: "8.4.29-jit", platform_id: "linux-musl-arm64"))
      .to eq(["jit", "musl"])
  end

  it "hands the release gem the -jit-aware line grammar" do
    expect(adapter.version_grammar_source).to eq(TebakoPhpBuilder::PhpVersion::LINE_GRAMMAR_SOURCE)
    expect(adapter.version_grammar_source).to include("(?:-jit)?")
  end
end
