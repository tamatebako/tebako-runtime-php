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

RSpec.describe TebakoPhpBuilder::Mlibs do
  let(:unit) do
    instance_double(TebakoPhpBuilder::LinkUnit).tap do |double|
      allow(double).to receive(:libraries) do |dir|
        %w[libtebako_driver.a libtfs.a].map { |name| File.join(dir, name) } +
          %w[libjemalloc.a libzstd.a].map { |name| File.join(dir, "closure", name) }
      end
    end
  end

  def tebako_libs(ostype, arch)
    platform = TebakoPhpBuilder::Platform.new(ostype, arch)
    described_class.new(platform: platform, link_unit: unit, link_unit_dir: "/lu").tebako_libs
  end

  it "leaves the closure's un-prefixed jemalloc off the ELF link line" do
    libs = tebako_libs("x86_64-linux", "x86_64")
    expect(libs).not_to include("libjemalloc.a")
    expect(libs).to include("-Wl,--start-group", "libtfs.a", "closure/libzstd.a")
  end

  it "leaves libjemalloc.a off the darwin link line too" do
    libs = tebako_libs("arm64-darwin", "arm64")
    expect(libs).not_to include("libjemalloc.a")
    expect(libs).to include("-Wl,-ld_classic", "libtfs.a", "closure/libzstd.a")
  end
end
