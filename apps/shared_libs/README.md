<!--
Copyright (c) 2026 Brighton Sikarskie
SPDX-License-Identifier: MIT
-->

# apps/shared_libs/

Reusable pure-Zig application-domain packages live here. Each package
carries its own `build.zig`, `build.zig.zon`, production sources in `src/`,
and unit tests in `tests/` (or inline `test` blocks).

## Domain ownership

First-party pure-Zig content packages (`fw_deflate`, `fw_xz`, `fw_webp`,
`fw_epub`, `fw_book`, `fw_jof`, `fw_layout`, `fw_reflow`, and siblings)
stay app-domain owned even when companion host compilers, packers, or
viewers under `apps/host/` reuse them. Those tools belong to the same
content vertical and do not create a platform-wide dependency contract.

A dependency used exclusively by one host tool may instead use a reserved
namespace. The future path `tools/<tool>/third_party/<component>` must not become a
general tools vendor bucket and requires an SBOM registry entry, upstream
manifest, SOUP qualification, license inventory entry, and raw-byte checkout
rule. No current dependency qualifies for tool-private ownership.

Platform and middleware dependencies with genuine cross-domain consumers are
pinned packages in `build.zig.zon`, not vendored.
