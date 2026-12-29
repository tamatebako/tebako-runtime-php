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
require "json"
require "open3"

RSpec.describe "scripts/compute_matrix.rb" do
  def matrix(env)
    out, err, status = Open3.capture3(env, File.join(REPO_ROOT, "scripts", "compute_matrix.rb"),
                                      "--format", "matrix")
    raise "compute_matrix failed: #{err}" unless status.success?

    JSON.parse(out).fetch("include")
  end

  def phps(env)
    out, err, status = Open3.capture3(env, File.join(REPO_ROOT, "scripts", "compute_matrix.rb"),
                                      "--format", "phps")
    raise "compute_matrix failed: #{err}" unless status.success?

    JSON.parse(out)
  end

  it "expands the catalog's -jit flavor lines into legs with jit => true" do
    legs = matrix({ "PHP_FILTER" => "8.4.29-jit" })
    expect(legs).not_to be_empty
    expect(legs.map { |leg| leg.fetch("php") }.uniq).to eq(["8.4.29-jit"])
    expect(legs.map { |leg| leg.fetch("jit") }.uniq).to eq([true])
  end

  it "keeps plain lines jit => false and the tidy set free of flavor lines" do
    legs = matrix({ "PHP_FILTER" => "tidy" })
    expect(legs.map { |leg| leg.fetch("php") }.uniq).to eq(["8.4.29"])
    expect(legs.map { |leg| leg.fetch("jit") }.uniq).to eq([false])
  end

  it "emits the flavor lines in --format phps" do
    expect(phps({ "PHP_FILTER" => "full" })).to include("8.4.29-jit", "8.5.14-jit", "8.6.1-jit")
  end
end
