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
require "fileutils"
require "tmpdir"
require "yaml"

$LOAD_PATH.unshift(File.join(REPO_ROOT, "scripts"))
require "check_contract"

RSpec.describe ContractCheck do
  def with_fixture(dir, catalog:, pins:)
    contract = YAML.load_file(File.join(REPO_ROOT, "contract.yml"))
    contract["php"] = { "catalog" => catalog, "full" => catalog.dup, "tidy" => catalog.dup }
    contract_path = File.join(dir, "contract.yml")
    File.write(contract_path, YAML.dump(contract))
    versions_path = File.join(dir, "versions.yml")
    File.write(versions_path, YAML.dump("versions" => pins))
    driver = File.join(dir, "lib.rs")
    File.write(driver, "pub const TEBAKO_CONTRACT_VERSION: u32 = 2;\n")
    described_class.new(contract_yml: contract_path,
                        schema_yml: File.join(REPO_ROOT, "schema", "contract.schema.yml"),
                        versions_yml: versions_path, driver_src: driver)
  end

  def pin(url: "https://www.php.net/distributions/php-8.4.29.tar.gz")
    { "url" => url, "sha256" => "0" * 64, "line" => "8.4" }
  end

  around do |example|
    Dir.mktmpdir("contract-spec") do |dir|
      @dir = dir
      example.run
    end
  end

  it "cross-locks a -jit line against its base version's source pin" do
    check = with_fixture(@dir, catalog: ["8.4.29", "8.4.29-jit"], pins: { "8.4.29" => pin })
    expect(check.errors).to eq([])
  end

  it "reports a -jit line whose base version carries no source pin" do
    check = with_fixture(@dir, catalog: ["8.4.29-jit"], pins: {})
    expect(check.errors).to include(a_string_including("php 8.4.29 is in the catalog but carries no source pin"))
  end

  it "reports a catalog line the version model rejects" do
    check = with_fixture(@dir, catalog: ["7.4.33-jit"], pins: { "7.4.33" => pin })
    expect(check.errors).to include(a_string_including("7.4.33-jit"))
    expect(check.errors).to include(a_string_including(">= 8.0"))
  end
end
