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

RSpec.describe TebakoPhpBuilder::ImageBuilder do
  let(:platform) { TebakoPhpBuilder::Platform.new("x86_64-linux", "x86_64") }

  def link_unit
    TebakoPhpBuilder::LinkUnit.new(cache_dir: "/unused", release: "v0.0.0",
                                   platform: platform, pid: "x")
  end

  def stage_tree(dir, opcache:)
    tree = File.join(dir, "staged")
    %w[bin include share].each { |d| FileUtils.mkdir_p(File.join(tree, d)) }
    FileUtils.mkdir_p(File.join(tree, "lib", "php", "build"))
    File.write(File.join(tree, "bin", "php"), "stub")
    if opcache
      ext_dir = File.join(tree, "lib", "php", "extensions", "no-debug-non-zts-20240924")
      FileUtils.mkdir_p(ext_dir)
      File.write(File.join(ext_dir, "opcache.so"), "stub")
    end
    tree
  end

  def assemble(dir, php_version:, opcache:)
    link_dir = File.join(dir, "link-unit")
    FileUtils.mkdir_p(link_dir)
    File.write(File.join(link_dir, "libtfs_preload.so"), "stub")
    builder = described_class.new(platform: platform, php_version: php_version,
                                  tebako_version: "9.9.9", src_sha256: "0" * 64,
                                  patch_set: "none (pristine php.net tarball, versions.yml pin)",
                                  link_unit: link_unit, link_unit_dir: link_dir, repo_root: REPO_ROOT)
    builder.assemble(stage_tree(dir, opcache: opcache), File.join(dir, "image"))
  end

  it "deploys lib/php.ini for a -jit line enabling OPcache with tracing JIT" do
    Dir.mktmpdir("image-builder-spec") do |dir|
      tree = assemble(dir, php_version: "8.4.29-jit", opcache: true)
      ini = File.read(File.join(tree, "lib", "php.ini"))
      expect(ini).to include("zend_extension=opcache")
      expect(ini).to include("opcache.enable_cli=1")
      expect(ini).to include("opcache.jit=tracing")
      expect(ini).to include("opcache.jit_buffer_size=64M")
    end
  end

  it "deploys a php.ini without zend_extension for a 8.5+ -jit line (OPcache built in)" do
    Dir.mktmpdir("image-builder-spec") do |dir|
      tree = assemble(dir, php_version: "8.5.14-jit", opcache: false)
      ini = File.read(File.join(tree, "lib", "php.ini"))
      expect(ini).not_to include("zend_extension")
      expect(ini).to include("opcache.enable_cli=1")
      expect(ini).to include("opcache.jit=tracing")
      expect(ini).to include("opcache.jit_buffer_size=64M")
    end
  end

  it "ships no php.ini for a plain line (the JIT stays off)" do
    Dir.mktmpdir("image-builder-spec") do |dir|
      tree = assemble(dir, php_version: "8.4.29", opcache: true)
      expect(File.exist?(File.join(tree, "lib", "php.ini"))).to be(false)
    end
  end

  it "fails named when a -jit build staged no opcache extension" do
    Dir.mktmpdir("image-builder-spec") do |dir|
      expect { assemble(dir, php_version: "8.4.29-jit", opcache: false) }
        .to raise_error(TebakoPhpBuilder::Error) do |error|
          expect(error.error_code).to eq(131)
          expect(error.message).to include("no opcache extension")
        end
    end
  end

  it "records the full line as provides.version and the base as language_version" do
    Dir.mktmpdir("image-builder-spec") do |dir|
      tree = assemble(dir, php_version: "8.4.29-jit", opcache: true)
      manifest = YAML.load_file(File.join(tree, "__tpkg__", "manifest.yaml"))
      provides = manifest.fetch("provides").fetch("provides")
      expect(provides["version"]).to eq("8.4.29-jit")
      expect(provides["language_version"]).to eq("8.4.29")
    end
  end
end
