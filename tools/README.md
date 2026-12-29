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

Multi-module Python tools (`mcp`, `vela`) keep entry modules in `src/` and
tests in `tests/`. Offline translation model/eval tools live in
[`bsikar/fw-translate`](https://github.com/bsikar/fw-translate). Single-file
scripts (`check_portability.py`) and data/fixture directories stay flat.

## Categories

| Category | Role & Notes |
| :--- | :--- |
| **Emulation & EIL** | Unmodified-ELF emulation lives in [`bsikar/ra8-emulator`](https://github.com/bsikar/ra8-emulator) (pinned in `ci/ci-config.json`); `tools/eil_harness` and `tools/ra8_emu_hil` drive emulation smoke and HIL checks. |
| **Image & asset builders** | `tools/exfat_mkimage` and `tools/mkfontimg` build FAT/exFAT volumes through `fw_fs`; `tools/font_to_c` embeds `.ttf` assets; `tools/ra8_gen` generates SBOM, pinouts, blue-noise masks, and fixtures; `tools/vela` emits offline Ethos-U55 `.npub` streams (nothing Vela emits is linked into firmware). |
| **Verification & CI** | `tools/ra8_build_checks`, `tools/ra8_ci_tools`, `tools/ra8_size_gates`, `tools/ra8_verify`, `tools/check_rtos_module_relocs`, `tools/firmware_fingerprint`, and `tools/firmware_report` enforce size, relocation, portability, and test gates. |
| **Flashing & MCP** | `tools/ra8_dfu_tool`, `tools/gen_jlink_w4`, `tools/merge_ihex`, `tools/ra8_dev`, and [`tools/mcp`](mcp/README.md) support flashing, firmware packaging, and stdio MCP workflows. |
| **Image signing** | Root-of-trust key ceremony and public-key provisioning run via `scripts/secrets/rot_provision.sh` (never hand-run half a ceremony). |
