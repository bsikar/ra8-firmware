> **Status: RETIRED (RA8FW-1639)** -- Upstream SOUP removed from `build.zig.zon` / `apps/shared_libs/third_party/` and replaced by first-party `fw_xz`.

# SOUP Evaluation: `xz_embedded` vs Zig 0.17.0 `std.compress.xz`

- **Date**: 2026-12-12
- **Ticket**: `RA8FW-1587` (parent `RA8FW-1434`)
- **Status**: **Retain `xz_embedded` on Zig 0.17.0** (hard blocker: Zig `0.17.0` `std.compress.xz.Decompress` omits block checksums, ignores filter properties, uses dynamic `ArrayList` allocation, and ships unimplemented `TODO` paths)
- **Component**: `apps/shared_libs/third_party/xz_embedded/` (pinned upstream commit `ae63ae3a`, 0BSD, unmodified behind `apps/shared_libs/fw_unarch/inc/xz_config.h`)
- **Qualification record**: [xz_embedded.md](xz_embedded.md)

## Context

As part of the SOUP reduction pass (`RA8FW-1434`), `apps/shared_libs/third_party/xz_embedded/` was evaluated against Zig `0.17.0`'s `std.compress.xz` (`lib/std/compress/xz/Decompress.zig` and `lib/std/compress/lzma2.zig`) behind `apps/shared_libs/fw_unarch/src/unarch_xz_abi.zig` (`unarch_xz.h`).

## Technical Blockers in Zig 0.17.0 `std.compress.xz`

Inspection of `/home/bsikar/opt/zig-0.17.0/lib/std/compress/xz/Decompress.zig` and `lib/std/compress/lzma2.zig` identifies four blocking gaps for hostile-input, zero-heap firmware decoding:

1. **Block integrity verification is disabled (`// TODO`):**
   - `Decompress.zig` lines 167..180 read the `.crc32`, `.crc64`, and `.sha256` trailer values and discard them with commented-out `// TODO` checks (`_ = declared_checksum;`). Corrupted or tampered compressed blocks pass silently without `WrongChecksum`, violating the integrity contract in `unarch_xz.h` and `test_unarch_xz`.
2. **LZMA2 filter properties / dictionary-size header byte is ignored:**
   - `Decompress.zig` line 228 discards the LZMA2 filter properties byte (`_ = try input.takeByte(); // TODO: use filter properties`) instead of validating or enforcing declared dictionary size bounds before decode.
3. **Incomplete stream index validation, panic stub, and empty test suite:**
   - Index record verification is stubbed (`// TODO: validate records`, `Decompress.zig` line 282), `discard` calls `@panic("TODO")` (line 119), and `lib/std/compress/xz/test.zig` is 0 bytes.
4. **Unbounded dynamic allocation vs `XZ_DEC_PREALLOC` contract:**
   - `std.compress.xz.Decompress.init(input, gpa, buffer)` and `std.compress.lzma2.Decode` / `AccumBuffer` (`lzma2.zig` lines 8..115) resize an `std.Io.Writer.Allocating` + `ArrayList(u8)` dynamically across blocks rather than decoding incrementally through a single pre-allocated circular dictionary and bounded `4 KiB` output window (`unarch_xz_pool.h`, `XZ_DEC_PREALLOC`) with per-iteration `ra8_decomp_budget_charge_*` decompression-bomb enforcement.

## Conclusion and Re-Evaluation Criteria (Zig >= 0.18)

**Retain `xz_embedded` on Zig 0.17.0.** Replacing `xz_embedded` with Zig `0.17.0`'s `std.compress.xz` would break CRC32/CRC64 verification, fail-closed dictionary rejection, and bounded streaming guarantees exercised by `test_unarch_xz` and `fuzz_unarch_xz`. Re-evaluate when Zig `>= 0.18` completes `std.compress.xz` checksum verification, LZMA2 property/dictionary bounds, index validation, `discard`, stdlib tests, and bounded fixed-buffer streaming.
