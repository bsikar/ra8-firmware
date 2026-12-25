# ADR-0023: Direct Zig `@import` Boundary for First-Party Libraries

## Status

Accepted -- 2026-12-14 (`RA8FW-1516`).

## Context

Under the C-to-Zig incremental migration, roughly 53k lines of first-party C/C++
headers and the `docs/ZIG_ABI.md` representation contract existed so C callers
could consume Zig libraries through `*_abi.zig` wrappers (`export fn` +
`@cImport` / `translate-c`). With `RA8FW-1432` moving all first-party firmware,
libraries, shared libraries, and tests to Zig, maintaining internal C headers
and `*_abi.zig` shims between two Zig modules duplicates every interface,
forces `translate-c` overhead across internal boundaries, and hides Zig type
safety (`error!` unions, slices, tagged unions, and comptime interfaces) behind
C types.

## Decision

1. **Direct Zig `@import` for internal boundaries:** First-party packages under
   `libs/` and `apps/shared_libs/` expose native Zig modules in `build.zig` and
   consume one another via direct `@import(...)`.
2. **Restrict `export fn` / C ABI to external boundaries:** The `docs/ZIG_ABI.md`
   C ABI contract and `export fn ... callconv(.c)` wrappers apply only to:
   - external third-party C SOUP callbacks (while any C SOUP remains active),
   - hardware/linker/TrustZone entrypoints (`Reset_Handler`, vector/ISR symbols,
     and CMSE non-secure callable gateways), and
   - external host/emulator FFI contracts (`fw_rpc`, `ra8_target_model`).
3. **Portable seams (`RA8FW-618`/`1182`):** Platform-agnostic separation between
   `libs/if*` / `apps/shared_libs/*` and `libs/hal/ra8_hal` is preserved using Zig
   module dependencies and comptime/struct interfaces rather than C header seams.
4. **Retirement sequence:** Internal callers convert to direct `@import` first
   (`RA8FW-1600`); once zero C/C++/Rust/SOUP callers remain for a shim, the
   obsolete `*_abi.zig` adapter and internal `.h` headers are deleted
   (`RA8FW-1601`).

## Consequences

- Eliminates duplicate C header + `*_abi.zig` maintenance for first-party Zig
  code.
- `translate-c` is no longer needed on internal library-to-library edges.
- `ZIG_ABI` boundary audits narrow to genuine SOUP, NSC, and external FFI seams.

## References

- `RA8FW-1516`, `RA8FW-1432`, `RA8FW-1600`, `RA8FW-1601`
- [`docs/ZIG_ABI.md`](../ZIG_ABI.md)
- [`libs/README.md`](../../libs/README.md)
