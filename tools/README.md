<!--
Copyright (c) 2026 Brighton Sikarskie
SPDX-License-Identifier: MIT
-->

# tools/

Host programs. Nothing here is linked into firmware; several link the
*firmware's own* libraries so host-generated artifacts are byte-identical to
what the board reads back. `ls tools/` is the registry, and each tool carries
its own `README.md` or `--help`.

## Source layout

Every compiled Zig tool keeps implementation sources in `src/`, with `build.zig`,
`README.md`, and integration-test drivers at the tool root. `just tools::build`
discovers every `tools/*/build.zig` (driving `just tools::list` and
`just tools::clean` too), installing binaries under `<tool>/build/bin/`; a
missing toolchain dependency fails loudly rather than silently skipping.

Multi-module Python tools (`epub_compile`, `mcp`, `vela`) keep entry modules
in `src/` and tests in `tests/`. Offline translation model/eval tools now live
in [`bsikar/fw-translate`](https://github.com/bsikar/fw-translate).
Single-file scripts (`check_portability.py`) and data/fixture directories stay
flat. Dependency ownership follows the product domain -- see
[`apps/shared_libs/README.md`](../apps/shared_libs/README.md) for the rule
governing content libraries and reserved `tools/<tool>/third_party/` paths.

## Categories

| Category | Role & Notes |
| :--- | :--- |
| **Emulation smoke** | Unmodified-ELF emulation lives in [`bsikar/ra8-emulator`](https://github.com/bsikar/ra8-emulator) (pinned in `ci/ci-config.json`); `scripts/emu/smoke.sh` gates every display app and chrome render. |
| **Image & content builders** | FAT/FAT32/exFAT builders write volumes through `fw_fs` so on-card layout matches target reads. Content compilers produce `.rabook` (`RBKC`), `JOF` tile atlases, MRAM library headers, and offline Ethos-U Vela `.npub` streams (nothing Vela emits is linked into firmware). |
| **Inspection & MCP** | Native viewers render or headlessly dump compiled documents; `rabook_imagepack` inspects and round-trip verifies first-party containers; [`tools/mcp`](mcp/README.md) exposes repo workflows over stdio MCP. |
| **Cache benchmarks** | Three host sweeps ([`tools/cache_bench`](cache_bench/README.md)) drive the real `fw_vmem`/`ra8_vsource` firmware stack to measure eviction policy, chunk size, and glyph-atlas sizing. |
| **Image signing** | Root-of-trust key ceremony and public-key provisioning run via `scripts/secrets/rot_provision.sh` (never hand-run half a ceremony). |
