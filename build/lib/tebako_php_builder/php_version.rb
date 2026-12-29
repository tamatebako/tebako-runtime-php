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

module TebakoPhpBuilder
  # php version model (tebako-runtime-python's PythonVersion analog —
  # the version predicates and the derived name grammar). The line
  # grammar is x.y.z with an optional FLAVOR suffix (x.y.z-jit): a build
  # ability rides the RELEASE LINE (the version string), never a new
  # selector axis — spec 28 §8's truffleruby native/jvm precedent.
  # "jit" is php 8.0+'s OPcache tracing JIT (--enable-opcache
  # --enable-opcache-jit): the same pristine source, a different
  # configure-time ability plus the env image's php.ini. The line flows
  # verbatim into the package/image names
  # (tebako-runtime-<tebako>-php-8.4.29-jit-<triplet>), the release
  # index's php_version identity, and the L1 manifest's provides.version;
  # provides.language_version stays the BASE version (a jit build speaks
  # exactly PHP 8.4.29 — constraints match the language level). The
  # source tarball carries its integrity pin in versions.yml keyed by the
  # base version (this factory IS the pin owner — no tamatebako source
  # factory exists for php yet).
  class PhpVersion
    # The one owner of the line grammar (spec 00 §10): the schema's
    # catalog pattern mirrors it (asserted by the lint gate passing on
    # the same strings), and the tebako-release gem's package-filename
    # parse interpolates LINE_GRAMMAR_SOURCE through this factory's
    # adapter (scripts/release_adapter.rb) — nothing re-derives it.
    # LINE_GRAMMAR_SOURCE stays anchor-free: the gem wraps it in its own
    # \A…\z package-name pattern (uploader.rb's parse_package_filename).
    LINE_GRAMMAR_SOURCE = '\d+\.\d+\.\d+(?:-jit)?'
    LINE_PATTERN = /\A(?<base>\d+\.\d+\.\d+)(?:-(?<flavor>jit))?\z/.freeze

    FLAVOR_JIT = "jit"

    # The JIT exists upstream in php 8.0+ (OPcache JIT landed in 8.0);
    # a jit line below the floor is a declaration bug — named error at
    # parse, never a configure surprise mid-leg.
    JIT_FLOOR = [8, 0].freeze

    # php 8.5 made OPcache always built into the binary and always loaded
    # (UPGRADING 8.5: the --enable-opcache/--disable-opcache configure
    # flags were removed and the build produces no opcache.so); earlier
    # lines build OPcache as an opt-in shared zend_extension (--enable-opcache).
    OPCACHE_BUILTIN_FLOOR = [8, 5].freeze

    def initialize(php_version)
      @php_version = php_version
      parse_line
    end

    attr_reader :php_version, :base_version, :flavor

    def jit?
      @flavor == FLAVOR_JIT
    end

    # True from php 8.5 (OPcache always compiled into the binary, no
    # shared opcache.so, --enable-opcache removed); false on 8.4 (OPcache
    # is an opt-in shared zend_extension).
    def opcache_builtin?
      (major_minor <=> OPCACHE_BUILTIN_FLOOR) >= 0
    end

    # The version's major.minor line as integers (8.4 for every 8.4.x,
    # flavored or not), so 9.x lines fall out naturally.
    def major_minor
      @major_minor ||= base_version.split(".").first(2).map(&:to_i)
    end

    # The abi_line the image manifest's provides block declares (spec 03
    # §2.2 — what native-extension payloads match their version constraint
    # against): the "8.4"-style line. (The exact PHP API version — the
    # Zend module API a compiled extension pins — rides the package's
    # .abi facet, read from the built source's Zend/zend_modules.h.)
    def abi_line
      major_minor.join(".")
    end

    # The interpreter API version the layout card declares (the schema's
    # required interpreter_api_version): php's "8.4"-style line. The
    # era-2 driver parses but does not gate on it.
    def api_version
      abi_line
    end

    private

    # Parse the line into base + flavor, enforcing the grammar and the
    # JIT floor. Named errors, exit 109 — a malformed line is a config
    # bug, never a silently misparsed name.
    def parse_line
      match = LINE_PATTERN.match(@php_version)
      unless match
        raise TebakoPhpBuilder::Error.new(
          "Invalid php version format '#{@php_version}'. Expected format: x.y.z or x.y.z-jit", 109
        )
      end
      @base_version = match[:base]
      @flavor = match[:flavor]
      return unless jit? && (major_minor <=> JIT_FLOOR) < 0

      raise TebakoPhpBuilder::Error.new(
        "the jit flavor needs PHP >= #{JIT_FLOOR.join(".")} (OPcache JIT landed in 8.0); " \
        "'#{@php_version}' is a declaration bug", 109
      )
    end
  end
end
