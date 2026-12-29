# The build chain — architecture and invariants

This document is the normative description of how this repository's CI
turns a pristine php.net source tarball into a verified runtime pair,
and of the pin contracts that keep the skeleton honest. **If you change
any workflow, the build tooling, the matrix computation, or a cache
key, update this file in the same PR.** A future agent that skips this
file and "just fixes" a red run is the classic failure mode — read it
first. (tebako-runtime-ruby's docs/build-chain.md is the ecosystem
reference; this file carries the php skeleton's subset.)

## The staged hierarchy

One reusable workflow, `_build-platform.yml` (tebako-runtime-python's
port), called by the three thin triggers (`build-linux-gnu.yml`,
`build-linux-musl.yml`, `build-macos.yml`) and by the `publish.yml`
coordinator. Stages:

1. **parity** — the contract gate's driver-source parity arm needs the
   pinned link-unit release's `lib.rs` off raw.githubusercontent.com, a
   fetch that flakes under near-simultaneous per-platform reads
   (tamatebako/tebako-runtime-python#4). ONE job fetches it (bounded
   retry) and hands it to compute as an artifact.
2. **compute** — the contract gate (`scripts/check_contract.rb`:
   contract.yml against `schema/contract.schema.yml`, the
   catalog ↔ versions.yml cross-lock, and the parity arm reading the
   stage-1 artifact via `TEBAKO_DRIVER_SRC`) runs first; then
   `scripts/compute_matrix.rb` expands this platform's legs from
   `contract.yml`'s catalog × `.github/matrix.json`'s env vocabulary
   under the dispatch filters. Every downstream value flows from these
   outputs — workflow YAML never hardcodes a version, a tag, or a SHA.
   The run's `SOURCE_DATE_EPOCH` (the HEAD commit's epoch, the ruby#381
   idiom) is computed here and exported to every leg.
3. **preflight** — the container digest pin (the ruby#381 idiom, born
   pinned here): `contract.yml container_digests` must equal the ghcr
   registry's CURRENT digest for the tag — per (container × leg arch) —
   before any leg spends compute; the build leg then pulls
   `name:tag@digest`. A retagged toolchain container fails the preflight
   by name instead of moving the compiler under the matrix, and a failed
   preflight skips the build legs outright.
4. **build** — one leg per (php × arch): `tools/build_runtime` → the
   macOS sign+notarize arm (spec 31; `ci/macos-sign-notarize-runtime.sh`,
   gated on `APPLE_SIGNING_ENABLED`, before the gates so every hash
   anchors the SIGNED bytes) → `ci/check_symbol_provenance.sh` →
   `tools/boot_smoke` → the `runtime-packages-<os>-<arch>-<php>`
   artifact. The linux legs docker-run the digest-pinned `tpkg-builder`
   image per step (the python factory's container grammar: the
   alpine-based musl image cannot host node actions, so the job-level
   `container:` form is out); the macos legs are runner-native. A `-jit`
   flavor line needs no extra provisioning: php's OPcache JIT builds
   in-tree from the bundled DynASM generator (no external LLVM/capstone),
   and its configure line + env-image `php.ini` are covered below.

   The sign arm's entitlement profile (`ci/runtime.entitlements`)
   carries **allow-dyld-environment-variables** — the load-bearing
   grant (tebako#1117's php cell; the tebako-runtime-r#5 precedent).
   The fs TU's second incarnation re-execs the exe with the
   driver-armed `DYLD_INSERT_LIBRARIES` (the in-image preload shim is
   the UNPATCHED interpreter's only VFS visibility), and the hardened
   runtime strips every `DYLD_*` variable at launch without the grant
   (macOS 14 — silently): the interpreter then runs shimless, every
   in-image read fails, and an entry inside the mount dies "Could not
   open input file" while `php -v` keeps answering. Proven on darwin-23
   (macOS 14.1.1 arm64) against the **published v0.1.0 pair itself** —
   its exe carries the hardened profile without the grant: the
   re-exec'd incarnation shows no `DYLD_INSERT_LIBRARIES`,
   `is_dir("/__tfs__")` answers false through the interpreter's own
   libc, a pressed payload's in-image entry dies "Could not open input
   file"; the same published exe re-signed adding ONLY this grant runs
   the identical probe green (`php-census-ok` + the in-image data
   reads). The macos-15 runners' dyld TOLERATES the omission, which is
   exactly how v0.1.0 shipped green through the boot smoke's
   shim-service scenario (`boot`'s layout-card read through the
   interpreter) — so the sign script asserts the embedded profile
   statically, three `<true/>` values AND each key by name. A macos-14
   acceptance canary leg (tebako-runtime-r's publish-leg shape) is the
   named follow-up; the smoke probe it would run already exists.
5. **publish** — only when the caller asked (`publish: true`): the leg
   that built a package publishes it and signs its served names from its
   OWN job (spec 13 §2a's de-rendezvous; the tebako-release gem's
   uploader + signer), then attests SLSA L3 provenance. A publish-layer
   failure re-runs as a minutes-long download + upload, never a rebuild
   (tebako-runtime-ruby#190).
6. **verify** — the terminal aggregate and the branch-protection gate.
   The build legs are a dynamic matrix whose check names shift with the
   catalog, so protection pins this job's stable check name; on publish
   runs the gate depends on the publish legs too.

`publish.yml` is the operator-facing coordinator (dispatch only):
three platform fan-outs over `_build-platform.yml`, the `force_rebuild`
release-object recreation (tebako-runtime-ruby#189), and the ONE release
job — the whole-matrix audit (the gem under `AUDIT_ONLY`), the registry
render (`tools/registry_update.rb`), and the registry bot PR. `publish`
defaults to **false**: publishing is an explicit operator act.

`lint.yml` is the static gate (no builds): the same contract check, the
catalog/matrix resolution (the explicit-version filter sample is read
from the catalog, never hardcoded in the workflow), a `ruby -c` sweep
over every authored ruby file, the rspec suite (`spec/`), and a parse
pass over every authored YAML/JSON.

## The inputs (both pinned, both verified)

- **php source** — `www.php.net/distributions/php-<v>.tar.gz`,
  sha256-pinned per base version in `versions.yml`. There is NO
  tamatebako php source factory; the tarball is upstream's pristine
  release. A `-jit` flavor line (`x.y.z-jit`) consumes the SAME tarball
  and pin as its base version (`PhpVersion#base_version`; the flavor is
  a configure-time ability, never a second source artifact).
  `SourceFetcher` downloads and verifies; a checksum mismatch is a
  named error, never a re-fetch.
- **the link unit** — `link-unit-<ver>-<pid>.tar.gz` from the pinned
  tamatebako/tebako release (`contract.yml link_unit_release`), fetched
  through the ruby factory's `ci/link-unit-download.sh` digest-anchor
  idiom: the release API's per-asset `digest` is the anchor (the retired
  aggregate `SHA256SUMS` monolith is never read, tamatebako/tebako#1323),
  and the tfs CLI comes from the same pinned release. An empty pin, a missing
  asset, or a checksum mismatch are hard named errors — this factory
  has no source-build path for the driver stack.

Both download under `.build/downloads/` and are re-verified against the
pins on every use, so a poisoned or stale cache entry cannot survive a
pin bump.

## The Makefile-substitution law (the factory never edits php C source)

This repo is a **pure builder** of pristine upstream source. The driver
link is composed by build-time substitutions on php's GENERATED
`Makefile` (`PhpBuild#substitute_makefile`), never by a source patch:

- the CLI entry point's compile recipe gains `-Dmain=php_cli_main`
  (the interpreter's entry point renamed at compile time: `php_cli.c`
  through php 8.5, `php_cli_main.c` from php 8.6);
- `BUILD_CLI`'s link recipe gains `sapi/cli/tebako_php_main.o
  $(TEBAKO_LIBS)`;
- the `$(SAPI_CLI_PATH)` rule gains the fs TU object as a prerequisite,
  and the fs TU compile rule + the `TEBAKO_LIBS` variable land under a
  marker comment.

Every anchor must match exactly once; a php release whose
generated-Makefile grammar drifted is a named build error (exit 103),
never a half-applied edit. The substitution also removes the stale
`php_cli` objects it invalidates (make does not track recipe changes).

If a genuine php source need ever appears (a patch the runtime cannot
live without), the answer is a tamatebako **source factory** for php —
the tamatebako/ruby and tamatebako/python pattern — never a factory-
side hot-patch of php C source. Do not resurrect the incident-era
pattern the ruby factory's build-chain doc names.

## The -jit flavor line (OPcache tracing JIT)

A build ability rides the release line (the version string), never a
selector axis (spec 28 §8's truffleruby precedent; tebako-runtime-python's
`3.13.15-jit`/`3.14.7-jit` is the direct model). `PhpVersion` owns the
grammar (`x.y.z` + optional `-jit`, `LINE_GRAMMAR_SOURCE`), the 8.0 JIT
floor, and the base/flavor split; the schema mirrors the pattern,
`check_contract` parses every catalog line through the model and
cross-locks flavor lines to their base source pins, and the release
gem's package-filename parse interpolates the same grammar through
`scripts/release_adapter.rb`. Catalog and full carry
`8.4.29-jit`/`8.5.14-jit`/`8.6.1-jit`; tidy stays the plain `8.4.29`.

- **configure / OPcache shape (8.4 vs 8.5+):** `PhpVersion#opcache_builtin?`
  splits the upstream arms. On php 8.4 OPcache is an opt-in shared
  `zend_extension` (`--disable-all` disables it; `-jit` adds
  `--enable-opcache --enable-opcache-jit`). On php 8.5+ OPcache is always
  built into the binary and always loaded (the `--enable-opcache` flag was
  removed and no `opcache.so` exists — UPGRADING 8.5), so `-jit` adds
  `--enable-opcache-jit` alone and the plain line spells
  `--disable-opcache-jit` so the JIT is not compiled into the plain
  binary. `PhpBuild` extracts into a flavor-qualified source tree
  (`php-<base>-src-jit`) so plain and jit builds in one prefix never
  share a Makefile/object tree.
- **env image:** `ImageBuilder` deploys `lib/php.ini` — php's compiled-in
  `PHP_CONFIG_FILE_PATH` is `<mount-root>/lib` (`/__tfs__/lib`, verified
  against 8.4.29's configure) — with `opcache.enable=1`,
  `opcache.enable_cli=1`, `opcache.jit=tracing`,
  `opcache.jit_buffer_size=64M`. On 8.4 it also asserts the staged
  `opcache.so` under the compiled-in extension dir
  (`lib/php/extensions/no-debug-non-zts-<api>/`, named error 131 when
  missing) and carries `zend_extension=opcache`; on 8.5+ there is no
  shared object and no `zend_extension` line (upstream warns on it). The
  plain line ships no `php.ini`: on 8.4 OPcache/JIT are absent, on 8.5+
  upstream still loads OPcache but CLI is off and the JIT is not built.
- **plan / boot gate:** `compute_matrix` validates each line through
  `PhpVersion`, marks the leg `jit: true`, and skips a `-jit` line loudly
  on a platform/arch outside `Platform::JIT_OSES`/`JIT_ARCHES` (upstream's
  `host_cpu` whitelist `i[34567]86*|x86*|aarch64|amd64`; every current
  env row — linux-gnu x86_64, linux-musl x86_64/arm64, macos x86_64/arm64 —
  is admitted; musl is not excluded upstream and macOS arm64 is NTS, not
  ZTS). `tools/boot_smoke`'s `jit` scenario proves both directions: a
  `-jit` line reports OPcache loaded with
  `opcache_get_status()['jit']['on']` true and the configure command
  carries the flavor flags; a plain line reports OPcache/JIT absent (8.4
  extension/function absent; 8.5+ OPcache is upstream-always-loaded, so
  CLI off + no JIT + `--disable-opcache-jit` in the configure line). The
  macOS hardened-runtime JIT entitlement
  (`com.apple.security.cs.allow-jit`) is already in
  `ci/runtime.entitlements` — required for the `-jit` line.
- **shim fcntl compatibility (current link unit):** the consumed link
  unit's preload shim interposes `fcntl`/`fcntl64` with a 32-bit third
  argument (`arg: c_int` / the Darwin arm64 trampoline's `ldr w2`), so
  OPcache's startup `fcntl(lock_file, F_SETLKW, &struct flock)` returns
  `EFAULT` ("Cannot create lock - Bad address (14)") on every mounted
  boot. On `-jit` lines `PhpBuild#apply_jit_fcntl_compat` appends
  `JIT_FCNTL_COMPAT_MACRO` (`-Dfcntl=tebako_fcntl`) to the generated
  Makefile's `CPPFLAGS`; the fs TU's `tebako_fcntl` wrapper sends host
  fds to the raw `SYS_fcntl` syscall with the full pointer argument and
  delegates memfs fds (`tebako_fd_is_embedded`) to the shim's exported
  `fcntl_impl`. This is a generated-Makefile substitution (no php source
  patch); removal condition: delete the wrapper, macro and substitution
  when the consumed link unit's fcntl shim carries the pointer-width fix.
- **shared-extension allocator (php 8.4):** the closure's ELF
  `libjemalloc.a` defines un-prefixed `malloc`/`free`/`calloc`/`realloc`
  (the Darwin archive is `je_`-prefixed, no `malloc`, never pulled), and
  GNU ld scans the static group before libc — the exe's malloc family
  bound to jemalloc while a dlopen'd `opcache.so` (php 8.4's
  `zend_extension=opcache`) resolved its versioned `free@GLIBC_2.2.5` to
  glibc's, so `free(accel_globals->key)` aborted with "free(): invalid
  pointer" at shutdown on every 8.4 `-jit` boot. `Mlibs#link_libraries`
  drops `Mlibs::EXCLUDED_CLOSURE_LIBRARIES` (`libjemalloc.a`) on both
  link shapes: one allocator (libc's) across the exe and every extension
  it loads. Nothing in the unit needs jemalloc (the driver's `sdallocx`
  reference is weak).
- **caveats:** JIT benefit is workload-dependent (CPU-heavy loops gain,
  I/O-bound request scripts may see little or none — the Ruby JIT guide's
  caveat). `TEBAKO_MOUNT_ROOT` relocates the image mount while php's
  compiled-in config path still names `/__tfs__`, so the `-jit` line
  boots plain (no `php.ini`; CLI OPcache/JIT off) under an override.

## The cache architecture

One cache, keyed on what it contains:

| Cache | Key | Contents |
|-------|-----|----------|
| downloads + staged link unit | `tebako-php-dl-<os>-<arch>-<hash(contract.yml, versions.yml)>-v<CACHE_VER>` | `.build/downloads` (the sha256-verified tarballs + tfs CLI) and `.build/link-unit` (the staged unit) |

`save-always: true` — a red boot smoke must never tax the next leg a
cold re-download. The key carries the pins' hashes, so a pin bump mints
a fresh entry and the stale one ages out. `CACHE_VER` stays the manual
escape hatch — bump ONLY for a build-recipe shape change under
UNCHANGED pins, and say why in the workflow comment.

## The determinism notes

Born pinned: the toolchain container digests (recorded == live proven
in preflight) and both input pins above. `SOURCE_DATE_EPOCH` follows
the ruby#381 idiom: the compute job derives ONE epoch from the HEAD
commit (`git log -1 --format=%ct` under a full-history checkout) and
every leg stamps it into the image manifest's `identity.created`
(`ImageManifest` honors it; unset falls to epoch 0), so a same-commit
re-run stamps identically. The packed image's own metadata is
deterministic the same way (tfs-cli's mkimage honors the variable).

The optimization-flags honesty pair (tebako-runtime-python#79's
lesson, php-shaped): the gnu tpkg-builder container exports
`CFLAGS=-pthread`, and php's autoconf lets an environment CFLAGS
REPLACE its `-g -O2` default (CPython is immune — its optimization
flags ride a separate `OPT`) — the skeleton's first gnu builds shipped
an UNOPTIMIZED interpreter green under a boot-only gate. php records
no CFLAGS at runtime (`php -i` exposes only the Configure Command and
the Debug Build row), so the guard is two-sided: `PhpBuild#configure_env`
pins `CFLAGS=-O2 -pthread` explicitly on linux-gnu (the container's
export no longer decides the flags), `PhpBuild#recorded_cflags` reads
the ACTUAL flags back from the generated Makefile and fails the build
(exit 103) unless an `-O2`/`-O3` is present and no `-O0/-O1/-Og/-Od`
is, and the boot smoke's compute-floor scenario re-asserts the pair at
run time (the `.contract.yaml` card's `built_from.cflags` — the one
surface that records the flags — plus a fib(35) timing tripwire).

## Where each value lives (SSOT)

- Version catalog + pins (including `container_digests`,
  `macos_deployment_target`, `release_tooling`): `contract.yml`
  (+ `schema/contract.schema.yml`).
- Source url/sha256 pins: `versions.yml` (cross-locked to the catalog
  by `scripts/check_contract.rb`).
- Env vocabulary (os/arch/host/container): `.github/matrix.json`.
- The extension policy (`CONFIGURE_ARGS` + the flavor configure args
  `JIT_SHARED_OPCACHE_ARGS`/`JIT_BUILTIN_OPCACHE_ARGS`/
  `PLAIN_BUILTIN_OPCACHE_ARGS`), the fcntl compatibility macro
  (`JIT_FCNTL_COMPAT_MACRO`) and its wrapper (`tebako_fcntl` in
  `build/resources/tebako_php_main.c`), the excluded closure archives
  (`Mlibs::EXCLUDED_CLOSURE_LIBRARIES` in `mlibs.rb`), the Makefile
  substitution anchors, the mount root, the flags honesty pair:
  `build/lib/tebako_php_builder/php_build.rb` and `platform.rb`.
- The env image's jit php.ini content + path, the compile-time
  config-file/extension-dir contract it relies on: `image_builder.rb`
  (`JIT_PHP_INI_SETTINGS`, `PHP_INI_PATH`).
- The line grammar (`LINE_GRAMMAR_SOURCE`), the 8.0 JIT floor, the
  base/flavor split, and the 8.5+ `opcache_builtin?` shape split:
  `build/lib/tebako_php_builder/php_version.rb`.
- The release machinery (publish/sign/audit): the tebako-release gem at
  `contract.yml`'s `release_tooling` tag (tamatebako/tebako-release-tooling
  is the single owner); this repo carries only its identity + policy in
  `scripts/release_adapter.rb`. The shard's additive `capabilities`
  array (spec 13 §2a, tebako#1347) is declared there too: `jit` on a
  `-jit` flavor line, `musl` on the musl legs.
- The boot-contract scenarios: `tools/boot_smoke`.
- This architecture: `docs/build-chain.md`.
