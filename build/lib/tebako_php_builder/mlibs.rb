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
  # The tebako link line for the php cli exe link (the BUILD_CLI recipe's
  # appended $(TEBAKO_LIBS)): the scoped Rust staticlibs + the native
  # closure, ELF legs wrapped in -Wl,--start-group/--end-group (the
  # dwarfs/codec archives have circular member-level references).
  #
  # tebako-runtime-python's Mlibs port, reduced by php's extension policy
  # (README): the minimal static extension set binds NO openssl/zlib of
  # its own, so — unlike python — no platform static archives are
  # preferred over the closure's (python's covered_basenames drops the
  # closure's libssl/libcrypto/libz so its _ssl/zlib modules and the
  # closure share ONE copy; php has no second consumer, so the closure
  # rides COMPLETE minus EXCLUDED_CLOSURE_LIBRARIES). ELF legs wrap the
  # tebako set in -Wl,--start-group/--end-group (the dwarfs/codec
  # archives have circular member-level references); the static C++/gcc
  # runtime tail and the libc-family statics (rt/util, proven safe by the
  # ruby factory) follow the group; the rest of libc stays dynamic (always
  # present on a glibc/musl host). darwin links the full set by full path
  # under ld_classic (below). msys arrives with the windows leg — a
  # platform with no link shape here is a named error, never a wrong
  # link line.
  class Mlibs
    # The closure archive the exe never links: libjemalloc.a. On ELF it
    # defines UNPREFIXED malloc/free/calloc/realloc/posix_memalign (the
    # Darwin archive is je_-prefixed and defines no malloc, so ld never
    # pulls it), and GNU ld scans the static group before libc — php's
    # malloc family binds to jemalloc, so the EXE allocates with jemalloc
    # while a shared zend_extension loaded later (php 8.4's opcache.so on
    # the -jit line) still resolves its versioned free@GLIBC_2.2.5 to
    # glibc's. accel_globals->key — allocated through the exe's
    # __zend_malloc — then reaches glibc's free at shutdown: "free():
    # invalid pointer", aborting every 8.4 -jit boot (bare and mounted).
    # Nothing in the unit needs jemalloc (the driver's sdallocx reference
    # is WEAK), so dropping the archive keeps ONE allocator — libc's —
    # across the exe and every extension it dlopens.
    EXCLUDED_CLOSURE_LIBRARIES = %w[libjemalloc.a].freeze

    def initialize(platform:, link_unit:, link_unit_dir:)
      @platform = platform
      @link_unit = link_unit
      @link_unit_dir = link_unit_dir
    end

    # The $(TEBAKO_LIBS) value substituted into the generated Makefile.
    def tebako_libs
      if @platform.macos?
        darwin_libs
      elsif @platform.linux?
        elf_libs
      else
        raise TebakoPhpBuilder::Error.new(
          "no tebako link line for #{@platform.ostype} yet — msys arrives with the windows leg", 112
        )
      end
    end

    private

    # The closure archives the exe actually links: the unit's inventory
    # minus EXCLUDED_CLOSURE_LIBRARIES (the allocator class above).
    def link_libraries
      @link_unit.libraries(@link_unit_dir).reject do |path|
        EXCLUDED_CLOSURE_LIBRARIES.include?(File.basename(path))
      end
    end

    # ELF legs: the group around the tebako set (the closure minus the
    # excluded archives — the class comment's no-second-consumer rule),
    # then the static C++ runtime, then the libc-family tail statically
    # where ruby proved it safe (rt/util), the rest dynamically (always
    # present on a glibc/musl host).
    def elf_libs
      tail = %w[-static-libgcc -l:libstdc++.a -lgcc_eh]
      tail += @platform.musl? ? %w[-ldl -lpthread] : %w[-l:librt.a -l:libutil.a -ldl -lpthread]
      (["-Wl,--start-group"] + link_libraries + ["-Wl,--end-group"] + tail).join(" ")
    end

    # darwin: the full set by full path under ld_classic — Apple ld
    # implements neither -l:<file> nor --start-group, and ld_classic
    # resolves the cargo-bundled vague-linkage duplicates by the ODR rule
    # (tebako-runtime-ruby's Xcode 15 lesson; tebako-runtime-python's
    # darwin_libs is the proven shape). The closure rides COMPLETE minus
    # the excluded archives (php's
    # extension set binds no platform openssl/zlib of its own — the
    # class comment's no-second-consumer rule).
    # Security.framework: the v2.8.4+ unit's driver embeds the trust
    # bridge's OS-store enumeration (rustls-native-certs →
    # security-framework objects) — its kSec*/_Sec*/_CMS* references
    # resolve only against the system Security framework.
    # CoreFoundation.framework: the same driver's core_foundation /
    # rustls_platform_verifier objects reference _CFURL*/_CFUUID*/
    # _kCF* symbols — ruby's and python's OWN configure lines already
    # pull CoreFoundation on darwin, so their mlibs never names it;
    # php's does not, so this factory's line must (the first local macOS
    # link died on exactly this undefined set).
    def darwin_libs
      (["-Wl,-ld_classic"] + link_libraries +
       %w[-framework CoreFoundation -framework Security -lc++ -lc++abi]).join(" ")
    end
  end
end
