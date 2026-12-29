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

RSpec.describe TebakoPhpBuilder::PhpBuild do
  def build_args(php_version)
    platform = TebakoPhpBuilder::Platform.new("x86_64-linux", "x86_64")
    described_class.new(platform: platform, php_version: php_version, prefix: "/p",
                        tarball: "/t.tar.gz", src_sha256: "0" * 64,
                        link_unit: nil, link_unit_dir: "/l", repo_root: REPO_ROOT)
                   .configure_args
  end

  it "leaves the 8.4 plain line without OPcache/JIT flags" do
    args = build_args("8.4.29")
    expect(args).not_to include("--enable-opcache", "--enable-opcache-jit")
    expect(args).to include("--disable-all", "--enable-cli", "--enable-phar")
  end

  it "enables shared OPcache + JIT on the 8.4 -jit line" do
    args = build_args("8.4.29-jit")
    expect(args).to include("--enable-opcache", "--enable-opcache-jit")
  end

  it "enables JIT only (OPcache is built in) on the 8.5+ -jit line" do
    args = build_args("8.5.14-jit")
    expect(args).to include("--enable-opcache-jit")
    expect(args).not_to include("--enable-opcache")
  end

  it "disables the always-built-in JIT on the 8.5+ plain line" do
    args = build_args("8.5.14")
    expect(args).to include("--disable-opcache-jit")
    expect(args).not_to include("--enable-opcache-jit", "--enable-opcache")
  end

  it "carries the fcntl compatibility macro used by the -jit Makefile substitution" do
    expect(described_class::JIT_FCNTL_COMPAT_MACRO).to eq("-Dfcntl=tebako_fcntl")
    wrapper = File.read(File.join(REPO_ROOT, "build", "resources", "tebako_php_main.c"))
    expect(wrapper).to include("int tebako_fcntl(int fd, int cmd, ...)")
    # The wrapper's raw-syscall path takes SYS_fcntl from the platform's
    # <sys/syscall.h> — never a hardcoded Darwin number, which on Linux
    # would name a different syscall than fcntl.
    expect(wrapper).to include("#include <sys/syscall.h>")
    expect(wrapper).not_to match(/#define SYS_fcntl\s+\d+/)
  end
end
