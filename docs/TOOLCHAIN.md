<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Brighton Sikarskie -->

# Toolchain Reference

Authoritative record of which tool version runs on which machine, why the three
build/verify environments differ, and how to keep them from silently diverging.
Read this before diagnosing a gate that passes locally but fails in CI (or vice
versa) -- the cause is almost always a version skew documented below.

> Scope: this is a **reference** document (per the docs/ policy: architecture,
> policy, reference, and certification artifacts only). It does not track
> transient work -- use GitHub issues for that.

---

## 1. The three environments

| Environment | Role | Can do | Cannot do |
|-------------|------|--------|-----------|
| **Mac** (Apple Silicon) | ARM cross-builds + code authoring + containerized Linux builds | `arm-none-eabi-gcc`, `clang-format`, `zig`, `git` | Low-address host unit tests require Linux (`mmap MAP_FIXED <4 GiB`) |
| **Linux host** | Host unit tests, coverage, static checks, ARM cross-build | Full host-side + cross toolchain | -- |
| **CI** (`.github/workflows/`) | Verification builds on push/PR | Pinned toolchain container | -- |
| **HIL rig** (Linux controller + on-board J-Link) | Silicon validation (flash + read EK-RA8D2, FPB-RA8E1, and FPB-RA4T1) | The only oracle for cache/power/TZ/timing | -- |

**Golden rule:** use the devcontainer gates on the **Mac**, the native gate list on the
**dev box**, silicon validation on the **HIL rig**, and treat **CI as the
arbiter**.

HIL-facing shell entrypoints use the supported hosts' fixed `/bin/bash -p`.
This is an intentional security exception to portable env shebangs: the HIL
call graph crosses SSH, generated services, and physical-hardware boundaries,
so it must ignore `BASH_ENV` and exported shell functions from its caller.

Local builds and CI use the same pinned tool versions listed below.

---

## 1.1 Repository bootstrap

`scripts/dev/setup_python.sh` is the supported bootstrap on macOS, Linux, and WSL2. The only
tools it expects in advance are Git, `just`, a stdlib Python 3.11 through
3.14, and trusted CA certificates/network access for the first fetch. uv
creates the environment; host `venv` and `pip` are not bootstrap
prerequisites. It:

1. creates or updates the ignored `.venv` from exact runtime pins in
   `pyproject.toml` and the complete transitive set in `uv.lock`;
2. installs only the pinned Python tools it names (`ruff`, `cmake-format`,
   `cmake-lint`, `yamllint`); it never invokes system pip.

The immutable-HEAD Git hook launchers are the separate `just hooks` step. The
container image is built straight from `.devcontainer/Dockerfile` (use
`.devcontainer/` directly with Podman/Docker/VS Code). Inside that image the compiler and analyzer
installation created by the bootstrap is immediately usable for ordinary
development commands without modifying host packages.

No step writes into the host's system Python. Use `scripts/dev/setup_python.sh` for the
lighter Python-and-hooks refresh when the container image is already current.
Linux fleet machines remain provisioned through the declared Ansible roles.
`tools/ra8_emulator` builds directly with the pinned Zig toolchain (`just apps::emulator::build_emu`)
and requires no separate emulator dependency installer.
Native Windows is limited to the tested uv bootstrap mapping; use WSL2 for the
full repository. See
[Python Environments and Lock Maintenance](PYTHON_ENVIRONMENTS.md) for group,
managed-service, and lock-update ownership.

---

## 2. Version matrix

Target = the version CI uses (the authority). Keep every environment on the
target; the "status" column flags the known skews.

| Tool | Target (CI) | Mac | dev box | Status |
|------|-------------|-----|---------|--------|
| `arm-none-eabi-gcc` (ship binaries) | **15.2.rel1** (`/opt/arm-gnu-toolchain-15.2`: runner + devcontainer, latter by URL+sha256; 13.3 fallback) | **15.2.1** (`~/opt/arm-gnu-toolchain-15.2`) | **15.2.1** (`/opt/arm-gnu-toolchain-15.2`) | **CONVERGED** -- pinned 15.2.rel1 (13.3 fallback), enforced; see 3.1 |
| host `gcc` / `g++` (host tools / tests) | **gcc-14** / **g++-14** (Ubuntu 26.04 devcontainer) | n/a (host tests SIGKILL) | **gcc-14** / **g++-14** | CONVERGED -- pinned major in `.devcontainer/Dockerfile` and `check_tool_versions.py` |
| `zig` (host tools, emulator, Zig build graph) | **0.17.0** (`ZIG_VERSION`, devcontainer `/usr/local/zig`) | 0.17.0 | 0.17.0 | CONVERGED -- checked by `check_tool_versions.py` |
| `just` | **1.58.0** (`JUST_VERSION`, devcontainer) | 1.58.0 | 1.58.0 (`/usr/local/bin`) | CONVERGED -- checked by `check_tool_versions.py` |
| `clang-format` | **22.1.8** (`clang-format-22`) | 22.1.8 (Homebrew LLVM) | 22.1.8 (`clang-format-22`) | CONVERGED -- see 3.2 |
| `ruff` | **0.16.10** (`pyproject.toml` / `uv.lock`) | 0.16.10 (`.venv`) | 0.16.10 (`/opt/ra8-python-tools`) | CONVERGED -- see 3.4 |
| `shfmt` | **3.13.1** | 3.13.1 | 3.13.1 (`/usr/local/bin`) | CONVERGED -- see 3.4 |
| `shellcheck` | **0.11.0** | 0.11.0 | 0.11.0 (`/usr/local/bin`) | CONVERGED -- see 3.4 |
| `go` (host CLI toolchain) | **1.27.1** (`GO_VERSION`, devcontainer `/usr/local/go`) | 1.27.1 (Homebrew) | 1.27.1 (`/usr/local/go`, provisioned) | CONVERGED -- checked by `check_tool_versions.py` |
| `rustc` / `cargo` (host tests and ABI fixtures) | **1.89.0** (`RUST_VERSION`, official distribution in the devcontainer) | use the devcontainer until locally installed | **1.89.0** | CONVERGED -- checked by `check_tool_versions.py` |
| `cmake-format` / `cmake-lint` | **0.6.13** (`cmakelang`, `pyproject.toml` / `uv.lock`) | 0.6.13 (`.venv`) | 0.6.13 (`/opt/ra8-python-tools`) | CONVERGED -- see 3.5 |
| `yamllint` | **1.38.0** (`pyproject.toml` / `uv.lock`) | 1.38.0 (`.venv`) | 1.38.0 (`/opt/ra8-python-tools`) | CONVERGED -- see 3.5 |
| `hadolint` | **2.15.1** (`HADOLINT_VERSION`, devcontainer `/usr/local/bin`) | 2.15.1 | 2.15.1 (`/usr/local/bin`) | CONVERGED -- checked by `check_tool_versions.py` |

---

## 3. Known divergences + how to handle each

### 3.1 arm-none-eabi-gcc: converged on 15.2.rel1 (with 13.3.rel1 fallback) everywhere (T5-02)

Codegen correctness on the attacker-facing `miniz` ZIP inflater is
version-specific (arm-gcc 13.3 miscompiles it under strict aliasing where other
majors do not; worked around with `-fno-strict-aliasing` on the SOUP TUs in
`cmake/ra8_add_app.cmake`), so every environment is pinned to the **same** Arm GNU
Toolchain release: **15.2.rel1** (gcc `15.2.1`), while preserving backward-compatible
fallback support for **13.3.rel1** (gcc `13.3.1`).

**How the pin is enforced:**
- **Install path + HINTS.** Each environment installs 15.2.rel1 at a standard
  path: the runner, devcontainer and dev box at
  `/opt/arm-gnu-toolchain-15.2`, and the Mac at
  `~/opt/arm-gnu-toolchain-15.2`. `cmake/toolchain-ra8d2.cmake`
  `find_program`s the cross tools with `HINTS` on those paths (searched before
  13.3 and `PATH`), so the pinned 15.2 wins regardless of what stray arm-gcc sits on `PATH`
  (e.g. a Homebrew 14.x). Override with `-DRA8_ARM_TOOLCHAIN_BIN=<dir>`. The `scripts/emu` gates
  (smoke.sh, eil_all.sh, matrix.sh) additionally locate the toolchain at run
  time -- `RA8_ARM_TOOLCHAIN_BIN`, then PATH, then `/opt` and `~/opt`
  `arm-gnu-toolchain-*` layouts -- export it into PATH for the bare
  `arm-none-eabi-*` calls, and hand the same dir to the configure, so a local
  run needs no PATH surgery (see `scripts/builders/find_tools.sh`, which
  discovers `zig` the same way via `RA8_ZIG`).
- **Version assertion.** The toolchain file runs `-dumpfullversion` and requires
  major.minor `15.2` (or `13.3` fallback; patch-tolerant; rejects 13.2 and 14.x). A mismatch is a
  **FATAL error by default** (`RA8_STRICT_TOOLCHAIN` defaults ON) -- a build that
  silently picks up a stray arm-gcc fails loudly instead of shipping divergent
  codegen. Pass `-DRA8_STRICT_TOOLCHAIN=OFF` (or `RA8_STRICT_TOOLCHAIN=0` in the
  environment) for a deliberate one-off local build on a different toolchain.
- **Reproducible fetch.** `.devcontainer/Dockerfile` owns the 15.2.rel1 release
  and **URL + sha256** pins for supported host assets: Linux x86-64 /
  AArch64 and Darwin arm64. The container consumes the matching Linux
  `ARM_GCC_SHA256_X86_64` / `_AARCH64` archive and installs it to
  `/opt/arm-gnu-toolchain-15.2` -- byte-identical to the runner, bundling
  libstdc++ (the old apt `gcc-arm-none-eabi` did not, so C++ apps could not build
  in the devcontainer) and its own newlib. Linux and Darwin archives are
  platform-specific and therefore intentionally have different hashes. The
  base image is digest-pinned.

**To move the pin:** bump `ARM_GCC_RELEASE` + all four `ARM_GCC_SHA256_*` values
in the Dockerfile and `RA8_PINNED_ARM_GCC_VERSION` in the toolchain file. On
the Mac, download from
`developer.arm.com/downloads/-/arm-gnu-toolchain-downloads` and extract to
`~/opt/arm-gnu-toolchain-<rel>` with `--strip-components=1`; converge the dev
box through Ansible so its managed install moves under `/opt`. Keep the
`-fno-strict-aliasing` SOUP guard.

Every build environment should install the pinned toolchain release under
`/opt/arm-gnu-toolchain-15.2` (or `/opt/arm-gnu-toolchain-13.3`) with its
checksum verified.

### 3.2 clang-format: converged at 22.1.8

Homebrew LLVM and CI's `clang-format-22` both resolve to 22.1.8. The
`check_tool_versions.py` check asserts the pinned major (`clang-format-22`) so a
package drift cannot silently reformat the tree. (`clang-tidy` and `cppcheck`
were removed from `.devcontainer/Dockerfile` and `check_tool_versions.py`.)

### 3.3 zig: pinned at 0.17.0

`ZIG_VERSION=0.17.0` in `.devcontainer/Dockerfile` pins Zig for host tools
(`tools/*/build.zig`), `tools/ra8_emulator`, and the root `zig build` graph.
`check_tool_versions.py` enforces exact version parity against `ZIG_VERSION`.

### 3.4 ruff / shfmt / shellcheck on the dev box

CI pins ruff==**0.16.10**, shfmt **v3.13.1**, shellcheck **v0.11.0**. The dev box
ships ruff from `/opt/ra8-python-tools` and the native shell tools from
`/usr/local/bin`, all at the Dockerfile versions, so
the lint-py-shell gate on dev is CI-faithful. Local
`scripts/dev/setup_python.sh` installs the ruff pin in `.venv`; it also ensures
the devcontainer containing the two native shell tools.

Native release binaries are pinned by version **and** a per-architecture
sha256 in `.devcontainer/Dockerfile`. The container build and dev-box
provisioner download each asset to a temporary file, verify it, and only then
extract or install it. `check_download_installers.py` continuously guards that
flow and rejects the former curl-to-parser installer idioms.

**Resolve managed tools through a login shell.** The fleet profile prepends
`/opt/ra8-python-tools/bin`, so a non-login remote command may miss a provisioned
Python tool while `/bin/bash -p -lc "<cmd>"` sees it. Always use `/bin/bash -p -lc` when invoking managed tools over SSH.

### 3.5 cmake-format / cmake-lint / yamllint / hadolint

The container and Python checks pin `cmakelang`==**0.6.13**
(which provides both `cmake-format` and `cmake-lint`), `yamllint`==**1.38.0**,
and `hadolint` **2.15.1** (`HADOLINT_VERSION`). `scripts/dev/setup_python.sh`
installs the Python tools in the repository-local `.venv`; the devcontainer,
runner, and provisioned dev box install their Python tools in
`/opt/ra8-python-tools`. `hadolint` is installed as a pinned native binary in
those managed environments. The Dockerfile ARGs and `pyproject.toml`/`uv.lock`
are the single pin authorities checked by `scripts/checks/check_tool_versions.py`.

Configuration lives at the repo root: `.cmake-format.yaml` (shared by the
formatter and the linter), `.yamllint.yaml`, and `.hadolint.yaml`.

### 3.5 ccache: shared across agents, bypassed for instrumented builds

`cmake/ccache.cmake` wires ccache in as `CMAKE_<LANG>_COMPILER_LAUNCHER` for the
host builds, the arm-none-eabi cross builds and the containerised gate run
alike, and the dev box points every one of them at one shared cache
(`CCACHE_DIR=/var/cache/ccache-ra8`). Measured on that box, a rebuild into a
*different* build directory goes from almost no hits to almost all of them,
for the cross build and the host test build alike.

Hits survive across build directories only because the cache sets `base_dir = /`
and `hash_dir = false` (and the runner exports the `CCACHE_BASEDIR` /
`CCACHE_NOHASHDIR` equivalents into the container). Every container gate run builds in a
fresh `mktemp` snapshot, so without that normalisation the hit rate is flat
zero rather than merely lower.

**Coverage and MC/DC builds deliberately bypass the cache** and say so
(`ccache: DISABLED for this build`). gcov records absolute source and object
paths inside the `.gcno`, so a cached object replayed into a different build
directory makes gcovr resolve nothing and report `no_working_dir_found` -- a
failure indistinguishable from a real coverage regression. Do not "fix" that
opt-out.

### 3.6 libunicorn (ra8_emulator): removed

ra8-emulator no longer uses Unicorn. It is a standalone Zig project, pinned at
`tools/ra8_emulator`, and builds with `zig build`: no CMake, no libunicorn, no
RA8_UNICORN_PREFIX, and nothing to pin. Its interactive UI is the Angular browser
workbench (`tools/ra8_emulator/src/interfaces/gui/`) served against
`ra8_emulator serve` (`just apps::emulator::serve`). The old Unicorn pin,
installer, and fail-loud version check (`scripts/ci/unicorn_pin.sh`,
`scripts/ci/install_unicorn.sh`, `scripts/checks/check_unicorn_version.sh`)
were retired and removed from this repository.

### 3.7 gcovr: retired with gcov-era coverage

gcovr was retired when gcov-era coverage instrumentation and
gates were removed. It is no longer declared in `pyproject.toml` or `uv.lock`.

---

---

## 4. Fast pre-push validation (Linux / devcontainer)

The Mac cannot run host tests. Run local checks on Linux (or inside `.devcontainer/`):

```bash
just checks::local          # Zig test slice + native C host test suite
just tests::ci_scripts      # CI config, affected-build, and HIL harness self-tests
zig build test              # Zig host tests
zig build arm               # ARM firmware cross-link slice
```

CI gates are owned by `ra8-ci` (`ra8-ci <task>`). Do not hand-assemble CI
gate scripts or poll GitHub REST endpoints in tight loops.

Gotchas:
- **A remote `cmd | tail` masks the exit code** (a pipeline returns `tail`'s
  status = 0). Capture `${PIPESTATUS[0]}` or inspect the full status line.
- **Mac `tar` embeds AppleDouble `._*` sidecars** -- use `COPYFILE_DISABLE=1`
  on macOS and remove any `._*` files before building so `file(GLOB)` does not
  pick them up.
- **`-T <listfile>` is read on the side it runs.** Pass explicit paths or
  stage the list on the target host.
- **Never pipe a tar into `ssh '/bin/bash -p -s' <<EOF`** -- the heredoc and
  tar both read stdin and collide.

---

See also: `CLAUDE.md` and [`.github/workflows/ci.yml`](../.github/workflows/ci.yml).
