# tebako-runtime-php

Builds the prebuilt tebako php runtime packages
(`tebako-runtime-<tebako-version>-php-<php-version>-<triplet>[.exe]`) that
the tebako bootstrap/shim resolves at press/run time. Modeled on
[tebako-runtime-python](https://github.com/tamatebako/tebako-runtime-python)
(itself on
[tebako-runtime-ruby](https://github.com/tamatebako/tebako-runtime-ruby)).

The package-name spelling carries the `php` language segment from the
first build — the [tebako#716](https://github.com/tamatebako/tebako/issues/716)
spelling, with **no era gate**: this factory was born after the lang-ful
spelling landed (the node factory's rationale), so no immutable
lang-less line exists to stay compatible with.

**Status: pre-release.** The chain — fetch/verify → configure/make →
driver link → env-image pack → packaging → provenance gate → boot smoke
— is implemented in `build/lib/tebako_php_builder/` and wired into three
platform workflows (`build-linux-gnu.yml`, `build-linux-musl.yml`,
`build-macos.yml` — thin triggers over `_build-platform.yml`), covering
linux-gnu x86_64, linux-musl x86_64 + arm64 (digest-pinned tpkg-builder
containers), and macos x86_64 + arm64 (runner-native, with the spec 31
sign+notarize arm gated on `APPLE_SIGNING_ENABLED`). The boot smoke
carries the compute-floor scenario (php `-i` flags + the contract card's
recorded CFLAGS + a fib(35) timing tripwire — tebako-runtime-python#79's
port, warn-tiered on macos x86_64 while tebako#1095 is live) and the
`jit` flavor probe both directions (a `-jit` line reports OPcache loaded
with `opcache_get_status()['jit']['on']` true; a plain line reports
OPcache absent), and the spec suite (`spec/`) proves the version grammar,
matrix engine, contract cross-lock, release capabilities and env-image
`php.ini` without real builds. The publish pipeline is present and
dispatch-proven — `publish.yml` (the python factory's coordinator port:
per-leg publish+sign via the tebako-release gem, SLSA attest,
`.manifest.json` shards, registry render) — but **no release has been
cut**: every increment stays draft-PR-only until the whole chain is green
end-to-end (the owner's rule). What is missing, each its own increment:
the first real release, the windows leg (needs the spec 17 §7 materialize
tier branches in the fs TU), the extension breadth + composer lane (the
census's payload scenarios), the hello-runtimes arm, the php.net release
monitor, and the full boot-contract parity suite.

## The driver is linked into the interpreter, not wrapped

php runtimes ship the spec-17 driver **linked into the `php` cli
executable** (the ruby/python pattern), not the java-style wrapper exe
(spec 29).

Rationale:

- The wrapper pattern exists for runtimes that arrive as third-party
  binaries we cannot relink (openjdk). php here is **source-built by
  us** — this factory fetches the pristine, sha256-pinned php.net
  release tarballs and compiles them — so the link step is ours, and
  the driver goes inside the exe: one process, no wrapper layer, no
  second argv/env contract.
- The boot/exit-code contract is then *literally* the ruby driver's:
  `TEBAKO_RUNTIME_IMAGE` handoff, `TEBAKO_MOUNT_ROOT` redirect with
  exit 65 (malformed) / 78 (ungranted), the same named errors.
- Contract 2 from day one: this factory has no contract-1 era (no
  merged env+app images, no embedded incbin image). The env image is
  always the standalone `.tfs` the driver mounts from
  `TEBAKO_RUNTIME_IMAGE`.

The link mechanism is build-time substitution on php's **generated
Makefile**, never a source patch (the python factory's Makefile.pre
analog): the CLI entry-point compile recipe gains `-Dmain=php_cli_main`
(the interpreter's entry point is renamed at compile time — through
php 8.5 `main` lives in `sapi/cli/php_cli.c`; php 8.6 split it into
`sapi/cli/php_cli_main.c`, so both recipes are matched and the file
without the definition ignores the macro), the `BUILD_CLI` link recipe
gains the fs TU object + `$(TEBAKO_LIBS)` (the scoped driver + tfs +
the native closure, Mlibs), and the fs TU's compile rule lands under a
marker comment. Every anchor must match exactly once — a php release whose
generated-Makefile grammar drifted is a named build error (exit 103),
never a half-applied edit.

## The unpatched interpreter: preload shim + re-exec

The architectural difference from ruby: no tamatebako php source
factory exists, so this factory fetches **pristine php.net tarballs** —
php's own libc file IO cannot see the driver's mounts (ruby carries
patch literals that reroute its IO; php does not). Visibility is spec
22's tier-1 preload interposition, composed by
`build/resources/tebako_php_main.c` (the fs TU, which replaces
`sapi/cli/php_cli.o`'s `main` in the interpreter link) in two process
incarnations — tebako-runtime-python's exact model:

1. The **first** incarnation boots the driver in-process
   (`tebako_driver_boot`): mounts the env image from
   `TEBAKO_RUNTIME_IMAGE` and every `--tebako-image` payload triple,
   verifies the image's layout card (`lib/tebako/layout.yaml`), applies
   the jail, rewrites argv to the resolved entry, and arms the
   preload-shim injection env from the layout grant. A preload library
   binds only at exec, so —
2. when the boot mounted anything, `main` **re-execs itself** with the
   rewritten argv and the driver-armed env (`LD_PRELOAD` +
   `TEBAKO_PRELOAD_SHIM` + `TEBAKO_TFS_MOUNTS`, sentinel
   `TEBAKO_PHP_BOOTED`). The shim's constructor re-mounts the
   serialized mount table in the child; the child skips the boot and
   runs `php_cli_main`, whose libc IO the shim now serves from the VFS.

The macOS entitlement plane of that re-exec (tebako#1117): the
hardened runtime strips `DYLD_INSERT_LIBRARIES` at launch unless the
exe carries `com.apple.security.cs.allow-dyld-environment-variables`
— so `ci/runtime.entitlements` carries it, and
`ci/macos-sign-notarize-runtime.sh` asserts it embedded by key name
(no runner can police the class at exec time: macOS 15's dyld
tolerates the omission — how the published v0.1.0 pair shipped green
without it — macOS 14 strips). The v0.1.0-on-darwin-23 A/B evidence
is recorded in `docs/build-chain.md`.

php needs no analog of `PYTHONHOME`: the interpreter's compiled-in
paths (the configure `--prefix`, the default `include_path`) spell the
baked mount root, and the shim serves the VFS at that path in the
child. `TEBAKO_MOUNT_ROOT`'s validated override is the driver's own
affair — the mounts move, never php's configuration.

Named exits are the driver's, surfaced unmodified: 65
(`TEBAKO_MOUNT_ROOT` malformed), 78 (ungranted override, or an env
image with no `preload_shim` grant — an unpatched php would boot
blind), 74 (re-exec failure), 69 (an unavailable payload image, named
on stderr).

## The extension set (v1 honest minimum)

The configure line is fixed (`PhpBuild::CONFIGURE_ARGS`):
`--disable-all --disable-cgi --disable-phpdbg --enable-cli
--enable-phar` — the honest minimal set: CLI SAPI only (no cgi, no
phpdbg), phar on (the ecosystem's own packaging form), every
extension **static in the exe** (nothing dlopened, nothing
host-provided). `--disable-all` flips every extension default off; the
always-on extensions (Core, date, hash, json, pcre, random, Reflection,
SPL, standard) are not options and ride regardless. The result links
against the libc family only — the audience rule (a user running tebako
packages installs nothing) holds by construction.

php-src is NTS (non-ZTS) — the upstream default; a ZTS flavor would be
a version-string flavor line when a payload census demands it (spec 28
§8's truffleruby precedent), never a new selector axis.

Extension breadth (openssl, mbstring, intl, …) and the composer lane
land together as their own increment: each added extension's library
closure must bind statically or ride the image, and composer needs
openssl + phar + a spawn-surface declaration — a design step, not a
flag flip.

## The -jit flavor line (OPcache tracing JIT)

A build ability rides the **release line** (the version string), never a
new selector axis — spec 28 §8's truffleruby native/jvm precedent, and
the tebako-runtime-python `3.13.15-jit` / `3.14.7-jit` precedent. The
line grammar is `x.y.z` with the optional `-jit` suffix
(`PhpVersion::LINE_PATTERN`): `8.4.29-jit`, `8.5.14-jit`, `8.6.1-jit`
build the **same pristine php.net tarball** as their base version and
publish as sibling runtime lines
(`tebako-runtime-<tebako>-php-8.4.29-jit-<triplet>`). The flavor lines
sit in `contract.yml`'s `catalog` and `full` sets; `tidy` deliberately
stays the plain `8.4.29` (the primary smoke set stays minimal).

- **Configure and OPcache shape (8.4 vs 8.5+):** php split OPcache's
  build shape at 8.5 (`PhpVersion#opcache_builtin?`).
  - **php 8.4:** OPcache is an opt-in shared `zend_extension`; `--disable-all`
    turns it off on the plain line, and the `-jit` line adds
    `--enable-opcache --enable-opcache-jit` (`PhpBuild`'s
    `JIT_SHARED_OPCACHE_ARGS`). `opcache.so` lands in the compiled-in
    extension directory inside the env image
    (`lib/php/extensions/no-debug-non-zts-<api>/`) alongside the static
    minimal extension set; `ImageBuilder` asserts it is staged (a missing
    `opcache.*` is a named build error, exit 131).
  - **php 8.5+:** upstream always builds OPcache into the binary and
    always loads it (the `--enable-opcache` flag was removed and no
    `opcache.so` exists — UPGRADING 8.5). The `-jit` line adds
    `--enable-opcache-jit` (`JIT_BUILTIN_OPCACHE_ARGS`); the plain line
    spells `--disable-opcache-jit` (`PLAIN_BUILTIN_OPCACHE_ARGS`) so the
    JIT is not compiled into the plain binary. `ImageBuilder` deploys no
    `zend_extension` line for these lines (upstream warns on it).
  In every case `ImageBuilder` deploys `lib/php.ini` — php's compiled-in
  config-file path is `<mount-root>/lib` (`/__tfs__/lib`, verified
  against 8.4.29's configure).
- **Runtime compatibility:** the link-unit preload shim installed today
  interposes `fcntl`/`fcntl64` with a 32-bit third argument; OPcache's
  startup lock takes `fcntl(lock_file, F_SETLKW, &struct flock)` and
  would fail `EFAULT` ("Cannot create lock - Bad address (14)") whenever
  the mount makes the shim active. On `-jit` lines `PhpBuild` appends
  `JIT_FCNTL_COMPAT_MACRO` (`-Dfcntl=tebako_fcntl`) to the generated
  Makefile's `CPPFLAGS`, routing every PHP/OPcache `fcntl` call through
  the fs TU's `tebako_fcntl` wrapper: host fds go to the raw `SYS_fcntl`
  syscall with the full 64-bit argument, and memfs fds are delegated to
  the shim's own exported `fcntl_impl` so its descriptor-flag semantics
  stay intact. Removal condition: drop the wrapper + Makefile substitution
  when the consumed link unit's `fcntl` shim carries the pointer-width
  fix.
- **Shared OPcache allocator (php 8.4):** the link unit's closure ships
  `libjemalloc.a`, whose ELF archive defines un-prefixed
  `malloc`/`free`/`calloc`/`realloc` (the Darwin archive is
  `je_`-prefixed and defines no `malloc`, so ld never pulls it). GNU ld
  scans the static group before libc, so php's malloc family bound to
  jemalloc while a dlopen'd `opcache.so` still resolved its versioned
  `free@GLIBC_2.2.5` to glibc — `free(): invalid pointer` aborted every
  8.4 `-jit` boot at shutdown. `Mlibs` drops the archive
  (`EXCLUDED_CLOSURE_LIBRARIES`) so the exe and every extension it loads
  share libc's allocator; nothing in the unit needs jemalloc (the
  driver's `sdallocx` reference is weak).
- **Default-on posture:** the shipped `php.ini` turns OPcache CLI and the
  tracing JIT on (`opcache.enable=1`, `opcache.enable_cli=1`,
  `opcache.jit=tracing`, `opcache.jit_buffer_size=64M`; on 8.4 it also
  carries `zend_extension=opcache`), matching python's
  `--enable-experimental-jit` default-on posture — choosing the `-jit`
  line means the JIT is on. The plain line ships no `php.ini`: on 8.4
  OPcache and the JIT are absent outright; on 8.5+ upstream always loads
  the OPcache extension, but the plain line's CLI path is off and its
  binary carries no JIT (`--disable-opcache-jit`), so
  `opcache_get_status()['jit']['on']` is never true. This upstream
  always-on OPcache is why the boot smoke's plain-direction probe checks
  extension/function absence on 8.4 and `opcache.enable_cli` off + no JIT
  on 8.5+.
- **Build-time only:** php's JIT uses the bundled DynASM generator
  (`ext/opcache/jit/ir/dynasm`) and the build host's C compiler — no
  external LLVM/capstone toolchain is needed, and the shipped runtime
  gains no system dependency.
- **Platform coverage:** upstream's `ext/opcache/config.m4` gates JIT on
  `host_cpu` `i[34567]86* | x86* | aarch64 | amd64`. Every env row this
  factory builds qualifies: linux-gnu x86_64, linux-musl x86_64 + arm64,
  macos x86_64 + arm64 (all NTS; the only upstream Apple restriction is
  arm64+ZTS, which NTS does not hit). musl is not excluded upstream
  (configure finds `mmap`/POSIX shared memory there); windows has no leg
  in this factory (`PhpBuild#configure` refuses msys until the spec 17 §7
  materialize tier lands). The matrix engine skips a `-jit` line on any
  platform/arch outside `Platform::JIT_OSES` / `Platform::JIT_ARCHES`
  loudly, never building with JIT silently disabled. On macOS the
  hardened-runtime JIT entitlement (`com.apple.security.cs.allow-jit`)
  is already in
  `ci/runtime.entitlements` — required for the `-jit` line, inert on the
  plain line.
- **Mount-root override:** `TEBAKO_MOUNT_ROOT` relocates the image mount;
  php's compiled-in config-file path still names the baked root
  (`/__tfs__`), so a `-jit` line under a mount-root override boots the
  plain behavior (no `php.ini` found; CLI OPcache/JIT off — and OPcache
  absent altogether on 8.4).
- **Workload caveat:** JIT benefit is workload-dependent — CPU-heavy PHP
  loops gain, while I/O-bound request scripts may see little or no
  improvement (the same caveat as the Ruby JIT guide).

## The artifacts (per version × triplet)

- `tebako-runtime-<tebako>-php-<php>-<triplet>[.exe]` — the
  interpreter: `php` cli with the spec-17 driver linked in (the fs TU
  as `main`).
- `tebako-runtime-<tebako>-php-<php>-<triplet>.tfs` — the env image:
  the php install tree with the build-time surface pruned (`bin/`
  wholesale — the build-tree php copy ships as the exe, `phar.phar`'s
  shebang names a host php, phpize/php-config are extension-build
  tooling — plus `include/`, `share/`, `lib/php/build/`), the preload
  shim at `lib/tebako/` (REQUIRED: the unpatched interpreter cannot
  read its own mounted image without it, so a missing shim is a hard
  build error, never the ruby factory's degrade), the layout card
  (`lib/tebako/layout.yaml`: era 2, `mount_root_override` granted,
  `preload_shim` path), and the L1 payload manifest
  (`__tpkg__/manifest.yaml`). Packed by `tfs mkimage` (the limnifs
  writer — the current default format; a build-time factory tool,
  never a runtime dependency of the shipped package).
- For a `-jit` line the env image also carries `lib/php.ini` (OPcache
  enabled for CLI with tracing JIT); on php 8.4 it also carries
  `opcache.so` (the shared Zend extension under the compiled-in extension
  directory), while on 8.5+ OPcache is built into the exe and no
  `opcache.so` exists. The plain line carries no `php.ini`.
- `<package>.abi` — the exe's abi facet: the Zend module API version a
  compiled extension pins (read from the built source's
  `Zend/zend_modules.h` `ZEND_MODULE_API_NO`); the release flow folds it
  into the manifest entry's additive `abi` key when publish lands.
- `<package>.contract.yaml` — the era-2 provenance card
  (`contract_era` / `mount_root` / `image_layout` / `built_from` + the
  additive `link_unit` block naming the consumed product unit).
- `<image>.sha256` — the checksum sidecar next to the env image, in the
  tebako store's trust-anchor shape (`"<sha256>  <filename>\n"`).

The exe ships **unstripped**: the symbol table is the
symbol-provenance gate's evidence on every platform, and runtime size
is not the gated artifact (the bootstrap is). The
`<package>.manifest.json` shard — the release manifest entry with the
sidecars folded in — is derived by the tebako-release gem at publish
time (spec 13 §2a's write-once per-leg metadata unit), never built
here; the factory emits exactly the sidecars it folds.

## The flow

```
www.php.net release tarball      tamatebako/tebako release
php-<v>.tar.gz (sha256-pinned    link-unit-<ver>-<pid>.tar.gz
in versions.yml)                 (spec-17 driver + tfs + closure)
        |                                   |
        v                                   v
   fetch + verify  ────────►  link the driver into the php cli
        configure && make (--prefix=<mount root>, NTS, static exts;
                           + flavor JIT flags on -jit: 8.4 shared OPcache
                           --enable-opcache, 8.5+ built-in --enable-opcache-jit)
                        |
                        v
        assemble env layout (install tree pruned + preload shim
        + layout card + L1 manifest)
        pack <package>.tfs  (tfs mkimage — limnifs writer)
                        |
                        v
        provenance gate (ci/check_symbol_provenance.sh)
        boot smoke (tools/boot_smoke: bare/boot/payload boots,
        TEBAKO_MOUNT_ROOT 65/78 parity, bad-mount 69, jit both ways)
```

The source tarballs are php.net's own (no tamatebako php source factory
exists yet); the link unit is a **published product release artifact**.
Both are consumed by pin (`versions.yml` sha256 / `contract.yml`
`link_unit_release`) — never source checkouts of sibling repos
(prebuilt artifacts flow downward).

## Matrix grammar

The env vocabulary lives in `.github/matrix.json` (five rows: linux-gnu
x86_64, linux-musl x86_64 + arm64 in the digest-pinned tpkg-builder
containers, macos x86_64 + arm64 runner-native); the
version catalog lives in `contract.yml` (the SSOT) — versions, tags,
and SHAs never appear in workflow YAML. The dispatch filters are
`php_filter=full|tidy|catalog|<list>`, `platform=all|linux-gnu|…`,
`arch_filter=all|x86_64|arm64` — the python factory's grammar, so the
next platform's increment adds a matrix row, never a re-derivation.
Flavor lines (`8.4.29-jit`, …) are ordinary catalog lines to the
filters; the matrix engine validates each line through `PhpVersion`,
marks a leg `jit: true`, and skips a `-jit` line loudly on an arch
outside the upstream JIT whitelist (`Platform::JIT_OSES` / `JIT_ARCHES`).
No extra per-leg provisioning is needed (bundled DynASM).

## contract.yml — the pins

- `contract_version: 2` — the bootstrap ↔ runtime contract (spec 17
  grammar). Floored at 2 by the schema: no contract-1 era exists here.
  Bump rules mirror the other factories' (+1 in lockstep with the
  compiled-in `TEBAKO_CONTRACT_VERSION`, same commit — enforced by the
  driver-source parity arm of `scripts/check_contract.rb`).
- `container_version: "v1"` + `container_digests:` — the tpkg-builder
  tag line and its immutable ghcr manifest digests (born pinned — the
  ruby#381 idiom); the preflight job proves recorded == live before any
  leg spends compute.
- `link_unit_release: "v2.8.66"` — the tamatebako/tebako release whose
  prebuilt link unit the legs consume (the v2.8 driver line plus the
  raw-syscall interposition pair, tebako#935/#937).
- `macos_deployment_target: "14.0"` — the macOS support floor
  (tebako-runtime-python#81's pin, same value): stamped into the exe's
  LC_BUILD_VERSION minos via `MACOSX_DEPLOYMENT_TARGET`
  (`PhpBuild#floor_env`) and asserted at the provenance gate.
- `release_tooling: "v0.5.1"` — the tamatebako/tebako-release-tooling
  tag the Gemfile pins (the publish/sign/audit machinery's single
  owner; the factory's policy rides `scripts/release_adapter.rb`).
- `php:` — the version catalog (`catalog` / `full` / `tidy` sets).
  The plain lines plus the `-jit` flavor lines (`8.4.29-jit`,
  `8.5.14-jit`, `8.6.1-jit`) in `catalog`/`full`; `tidy` stays plain.
  The per-version **source pins** (url + sha256, keyed by base version)
  live in `versions.yml`; `scripts/check_contract.rb` cross-locks the two
  (a catalog line's base version with no pin, or a pin no catalog line
  builds, is a config bug — a `-jit` line consumes its base version's
  tarball pin).

## Layout

- `VERSION` — the package version: package names and (eventually) the
  release tag follow it (`v$(cat VERSION)`). `0.1.0` is the opening
  line.
- `contract.yml` + `schema/` — the pins and the version catalog, and
  their JSON Schema; `scripts/check_contract.rb` validates (CI),
  including the driver-source parity arm (contract.yml ↔ the tebako
  driver's compiled-in contract version at the pinned link-unit
  release).
- `versions.yml` — the php.net source pins (url + sha256 per version).
- `scripts/versions` — emits the catalog / resolves the dispatch filter
  grammar / reads the pins (contract.yml is the SSOT).
- `scripts/compute_matrix.rb` — the matrix engine: catalog × env
  vocabulary under the dispatch filters → the leg matrix (with
  `host_id`, `link_unit_pid`, and `jit` for the flavor lines), plus the
  `--format env|phps` forms the release job's expectations read.
- `scripts/release_adapter.rb` — this factory's tebako-release
  declaration (repo, language, the package-name grammar's version
  capture, the shard's `capabilities` array: `jit` on a `-jit` line +
  `musl` on the musl legs) through the gem's adapter seam.
- `tools/build_runtime` — the build entry point (fetch → verify →
  build → link → pack → package → sidecars).
- `tools/boot_smoke` — the post-build acceptance gate (9 scenarios:
  bare/boot/payload/compute-floor/bad-mount + the `TEBAKO_MOUNT_ROOT`
  override trio + `jit` both directions). Needs `TEBAKO_TFS` (the tfs
  CLI, for the fixture images) and the runtime-packages tree.
- `tools/registry_update.rb` — the registry render (spec 04 §2's
  mirror): the release's `.manifest.json` shards → `tpkg-registry.yaml`.
- `build/lib/tebako_php_builder/` — the build model (the
  tebako-runtime-python `build/lib` port): Contract, Platform,
  PhpVersion, SourceFetcher, LinkUnit, Mlibs, PhpBuild, ImageBuilder,
  ImageManifest, ImagePackager, TfsTool, Builder.
- `spec/` — the rspec suite (no real builds): PhpVersion's line grammar
  + `-jit` floor, Platform's JIT-arch gate, the matrix engine's flavor
  legs, the contract cross-lock, release_adapter's `jit`/`musl`
  capabilities, ImageBuilder's `php.ini` + manifest facets.
- `build/resources/tebako_php_main.c` — the fs TU template (the
  interpreter's real `main`; see the re-exec section).
- `ci/check_symbol_provenance.sh` — the symbol-provenance gate: the
  exe defines `tebako_driver_boot` / `tebako_mount_point` /
  `tebako_driver_contract_version` / `main` / `php_cli_main`, and
  `main` forwards to `tebako_driver_boot`; plus the dependency-closure
  audits (ELF NEEDED under the glibc/musl allowlist; Mach-O dylibs
  confined to `/usr/lib/` + `/System/Library/` with the minos floor).
- `ci/macos-sign-notarize-runtime.sh` + `ci/runtime.entitlements` —
  the spec 31 sign+notarize arm (Developer ID Application, hardened
  runtime; gated on `APPLE_SIGNING_ENABLED`, inert without it).
- `.github/workflows/_build-platform.yml` — the one per-platform
  workflow (parity → compute → preflight → build → publish → verify),
  called by the three thin triggers (`build-linux-gnu.yml`,
  `build-linux-musl.yml`, `build-macos.yml`) and by `publish.yml` (the
  release coordinator: per-leg publish+sign fan-out, the whole-matrix
  audit, the registry render + bot PR).
- `.github/workflows/lint.yml` — the static gate: schema validation,
  catalog/matrix resolution, the `ruby -c` sweep, the rspec suite,
  YAML/JSON parse checks.

## Follow-ups

1. The first release (the pipeline is dispatch-proven; cutting
   `v0.1.0` is the owner's call, never the agent's).
2. The windows leg (needs the spec 17 §7 materialize tier branches in
   the fs TU).
3. Extension breadth + the composer lane (see the extension-set
   section).
4. The full boot-contract parity suite against the ruby driver's
   contract suite where the cases overlap.
5. The hello-runtimes acceptance arm.
6. The php.net release monitor.
