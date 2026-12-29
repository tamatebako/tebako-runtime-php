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

require "fileutils"
require "yaml"

module TebakoPhpBuilder
  # Assembles the env image's layout tree from the staged install
  # (PhpBuild#staged_prefix_tree): the php install tree with the
  # build-time surface pruned, plus the tebako contract card
  # (lib/tebako/layout.yaml), the preload shim (POSIX — REQUIRED: the
  # unpatched interpreter cannot read its own mounted image without it,
  # so a missing shim is a hard error here, never the ruby factory's
  # degrade), and the L1 payload manifest (__tpkg__/manifest.yaml). The
  # -jit flavor line also carries php.ini at lib/php.ini (php's compiled-in
  # PHP_CONFIG_FILE_PATH is <mount-root>/lib — verified with 8.4.29's
  # configure: /__tfs__/lib) enabling OPcache for CLI with the tracing
  # JIT; the plain line ships no php.ini. On 8.4 the jit line's OPcache is
  # the shared opcache.so staged under the compiled-in extension dir (the
  # php.ini carries zend_extension=opcache); on 8.5+ OPcache is always
  # built into the binary upstream, so the php.ini carries only the CLI/
  # JIT directives (no zend_extension line — upstream warns on it).
  #
  # The interpreter binary itself is NOT in the image — the exe ships
  # beside it (the image-era runtime's two-artifact shape). bin/ is
  # pruned wholesale: it carries the build-tree php copy (shipped as the
  # exe), the phar.phar stub (a dead-shebang script — its #! names a host
  # php), and phpize/php-config (extension-build tooling — build-time
  # surface a read-only runtime image never needs). The skeleton
  # declares NO spawn surface (provides.entrypoints): php ships no
  # console-script ecosystem of its own in this extension set — the
  # census's composer lane lands with the extension breadth increment.
  class ImageBuilder
    # The env image's own contract declaration (spec 18 C3), read by the
    # driver post-mount, before the interpreter starts: a missing layout
    # is an era-1 refusal; a mount_root != the exe's compiled-in root is
    # exit 78. Field set per docs/spec/schemas/layout.yaml (snake_case):
    # schema/version, era, image_layout, mount_root,
    # interpreter_api_version; the additive mount_root_override grant
    # (schema_minor 1) is emitted ALWAYS (the mounts move, never php's
    # configuration — the fs TU comment); the additive preload_shim grant
    # (schema_minor 2) names exactly the staged shim's in-image path.
    LAYOUT_DECLARATION = {
      "schema" => "layout",
      "schema_version" => 1,
      "era" => 2,
      "image_layout" => 1
    }.freeze
    LAYOUT_PATH = File.join("lib", "tebako", "layout.yaml").freeze

    # The -jit line's php.ini (the class comment): the compiled-in
    # config-file path is <mount-root>/lib, so lib/php.ini inside the
    # image root is what php reads at startup. On 8.4 zend_extension=opcache
    # resolves against PHP_EXTENSION_DIR (the compiled-in
    # <mount-root>/lib/php/extensions/no-debug-non-zts-<api> directory
    # make install populates with opcache.so) — no absolute path baked;
    # on 8.5+ OPcache is already in the binary, so no zend_extension line.
    # The plain line never deploys this file.
    PHP_INI_PATH = File.join("lib", "php.ini").freeze
    JIT_PHP_INI_SETTINGS = <<~INI.freeze
      opcache.enable=1
      opcache.enable_cli=1
      opcache.jit=tracing
      opcache.jit_buffer_size=64M
    INI

    # Pruned under the staged prefix tree (relative spellings): the
    # build-time surface (the class comment) and the man pages.
    PRUNE_TOP = %w[bin include share].freeze
    PRUNE_FILES = [File.join("lib", "php", "build")].freeze

    def initialize(platform:, php_version:, tebako_version:, src_sha256:, patch_set:, # rubocop:disable Metrics/ParameterLists,Metrics/MethodLength
                   link_unit:, link_unit_dir:, repo_root:)
      @platform = platform
      @php = TebakoPhpBuilder::PhpVersion.new(php_version)
      @tebako_version = tebako_version
      @src_sha256 = src_sha256
      @patch_set = patch_set
      @link_unit = link_unit
      @link_unit_dir = link_unit_dir
      @repo_root = repo_root
    end

    # Copy the staged prefix tree into a fresh tree at dest and deploy the
    # tebako surface; returns dest (the image root — its CONTENTS map onto
    # the mount root).
    def assemble(staged_tree, dest)
      FileUtils.rm_rf(dest, secure: true)
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r("#{staged_tree}/.", dest)
      prune(dest)
      deploy_preload(dest)
      deploy_layout(dest)
      deploy_php_ini(dest)
      deploy_manifest(dest)
      dest
    end

    private

    def prune(tree)
      PRUNE_TOP.each { |d| FileUtils.rm_rf(File.join(tree, d), secure: true) }
      PRUNE_FILES.each { |f| FileUtils.rm_rf(File.join(tree, f), secure: true) }
    end

    # The preload shim rides the env image at lib/tebako/ and is declared
    # via the layout's preload_shim grant, which the driver flows to the
    # injection env (LD_PRELOAD) and TEBAKO_PRELOAD_SHIM. The unpatched
    # php CANNOT read its own mounted image without the shim — its absence
    # from the link unit is a hard error (LinkUnit already fails the same
    # way; this is the staging side of the declaration's truthfulness).
    def deploy_preload(tree)
      src = @link_unit.preload_shim_path(@link_unit_dir)
      unless src && File.file?(src)
        raise TebakoPhpBuilder::Error.new(
          "no preload shim in the link unit at #{@link_unit_dir} — the image cannot declare " \
          "what it does not hold (the fs TU refuses such a boot with exit 78)", 131
        )
      end

      dest = File.join(tree, "lib", "tebako")
      FileUtils.mkdir_p(dest)
      FileUtils.cp(src, File.join(dest, File.basename(src)))
      puts "   ... preload shim: #{File.join(dest, File.basename(src))}"
    end

    def deploy_layout(tree)
      path = File.join(tree, LAYOUT_PATH)
      FileUtils.mkdir_p(File.dirname(path))
      declaration = LAYOUT_DECLARATION.merge(
        "mount_root" => @platform.mount_root,
        "interpreter_api_version" => @php.api_version,
        "mount_root_override" => true,
        "preload_shim" => File.join("lib", "tebako", @link_unit.preload_shim_name)
      )
      File.write(path, YAML.dump(declaration))
      puts "   ... env image layout declaration: #{path}"
    end

    # The -jit line's OPcache surface: on 8.4 assert the shared extension
    # make install staged (opcache.so under the compiled-in extension dir)
    # and deploy the php.ini that loads it; on 8.5+ OPcache is built into
    # the binary, so only the php.ini is deployed. A missing 8.4 opcache
    # extension is a named build error (131), never a jit line that boots
    # plain.
    def deploy_php_ini(tree)
      return unless @php.jit?

      opcache = @php.opcache_builtin? ? nil : staged_opcache_extension(tree)
      path = File.join(tree, PHP_INI_PATH)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, jit_php_ini)
      puts "   ... jit php.ini: #{path}#{opcache ? " (opcache: #{File.basename(opcache)})" : " (opcache built in)"}"
    end

    def staged_opcache_extension(tree)
      opcache = Dir.glob(File.join(tree, "lib", "php", "extensions", "*", "opcache.*")).first
      return opcache if opcache

      raise TebakoPhpBuilder::Error.new(
        "the -jit build staged no opcache extension under lib/php/extensions/ — " \
        "the env image cannot enable OPcache/JIT without it", 131
      )
    end

    def jit_php_ini
      lines = ["; tebako php runtime (-jit flavor): OPcache with tracing JIT on for CLI."]
      unless @php.opcache_builtin?
        lines << "; zend_extension resolves against the compiled-in PHP_EXTENSION_DIR."
        lines << "zend_extension=opcache"
      end
      "#{lines.join("\n")}\n#{JIT_PHP_INI_SETTINGS}"
    end

    def deploy_manifest(tree)
      path = TebakoPhpBuilder::ImageManifest.new(platform: @platform,
                                                 php_version: @php.php_version,
                                                 tebako_version: @tebako_version,
                                                 patch_set: @patch_set,
                                                 src_sha256: @src_sha256).deploy(tree)
      puts "   ... env image payload manifest: #{path}"
    end
  end
end
