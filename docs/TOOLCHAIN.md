<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Brighton Sikarskie -->

# Toolchain Reference

Authoritative record of pinned tool versions, environment differences, and
local pre-push validation. Check here first when a gate passes locally but
fails in CI.

## 1. Environments

| Environment | Role | Can do | Cannot do |
|-------------|------|--------|-----------|
| **Mac** (Apple Silicon) | ARM cross-builds, authoring, container builds | `zig`, `git`, `.devcontainer/` | Low-address host unit tests require Linux (`mmap MAP_FIXED <4 GiB`) |
| **Linux host** | Host unit tests, static checks, ARM cross-builds | Full host + cross toolchain | -- |
| **CI** (`.github/workflows/`) | Push/PR verification | Pinned toolchain container | -- |
| **HIL rig** (Linux + J-Link) | Live silicon validation (EK-RA8D2, FPB-RA8E1, FPB-RA4T1) | Oracle for cache/power/TZ/timing | -- |

**Golden rule:** use `.devcontainer/` on Mac, native gates on Linux, silicon
validation on the HIL rig, and treat **CI as the arbiter**.

HIL-facing shell entrypoints intentionally use `/bin/bash -p` so cross-SSH and
physical-hardware scripts ignore caller `BASH_ENV` and exported shell functions.

### Bootstrap

Run `scripts/dev/setup_python.sh` (or `just setup`) on macOS, Linux, or WSL2 to
create the repo-local `.venv` from `pyproject.toml`/`uv.lock`, and `just hooks`
for git hooks. See [`PYTHON_ENVIRONMENTS.md`](PYTHON_ENVIRONMENTS.md) for lock
maintenance and managed-environment ownership, and [`CONTRIBUTING.md`](../CONTRIBUTING.md)
for first-time clone steps.

## 2. Pinned Version Matrix

CI is the version authority; `scripts/checks/check_tool_versions.py` enforces
parity against `.devcontainer/Dockerfile` ARGs and `pyproject.toml`/`uv.lock`.

| Tool | Target (CI) | Pin authority |
|------|-------------|---------------|
| `zig` (`zig build`, `zig fmt`, `ld.lld`) | **0.17.0** | `ZIG_VERSION` in `.devcontainer/Dockerfile` |
| `just` | **1.58.0** | `JUST_VERSION` in `.devcontainer/Dockerfile` |
| `ruff` | **0.16.10** | `pyproject.toml` / `uv.lock` |
| `shfmt` | **3.13.1** | `.devcontainer/Dockerfile` (version + sha256) |
| `shellcheck` | **0.11.0** | `.devcontainer/Dockerfile` (version + sha256) |
| `yamllint` | **1.38.0** | `pyproject.toml` / `uv.lock` (`.yamllint.yaml`) |
| `hadolint` | **2.15.1** | `HADOLINT_VERSION` in `.devcontainer/Dockerfile` (`.hadolint.yaml`) |

## 3. Environment Notes

- **Pure-Zig toolchain (`zig` 0.17.0 + LLD):** First-party code is 100% Zig
  (`scripts/checks/check_language_ledger.py`). `arm-none-eabi-gcc`,
  `.clang-format`, `.clangd`, `gcovr`, and `libunicorn` are retired;
  `ra8-emulator` is a standalone pure-Zig repo (`bsikar/ra8-emulator`) pinned
  by commit SHA in `ci/ci-config.json` and resolved by
  `scripts/emu/resolve_emulator.sh`.
- **Managed tools over SSH:** Fleet Linux hosts prepend
  `/opt/ra8-python-tools/bin` in login profiles; invoke managed tools over SSH
  with `/bin/bash -p -lc "<cmd>"`.
- **Verified downloads:** Native binaries are pinned by version and per-arch
  sha256 in `.devcontainer/Dockerfile` (guarded by
  `check_download_installers.py`).
- **File-size gate:** `scripts/checks/check_file_size.py` enforces the 1,000
  production-line ceiling above the first column-0 `test` block.

## 4. Fast Pre-Push Validation (Linux / Devcontainer)

```bash
just checks::local          # Zig host tests + policy/lint checks
just tests::ci_scripts      # CI config, affected-build, and HIL harness self-tests
zig build test              # Zig host tests
zig build arm               # ARM firmware cross-link slice
```

CI gates are owned by `ra8-ci` (`ra8-ci <task>`). Remote shell gotchas:
capture `${PIPESTATUS[0]}` instead of piping a command directly into `tail`,
set `COPYFILE_DISABLE=1` when creating tarballs on macOS so AppleDouble `._*`
files are omitted, and never pipe a tar into `ssh '... -s' <<EOF`.

See also: [`AGENTS.md`](../AGENTS.md) and
[`.github/workflows/ci.yml`](../.github/workflows/ci.yml).
