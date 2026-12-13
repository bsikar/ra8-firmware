# libs/ra8_zig_levelx

First-party freestanding Zig 0.17.0 NOR/NAND flash wear-leveling block store
implemented to retire vendored Eclipse ThreadX LevelX (`RA8FW-1611`).

## Features

- **Zero dynamic allocation:** All mapping caches, erase-count arrays, bad-block
  tables, and scratch buffers are caller-supplied bounded slices.
- **NOR sector-mapped FTL (`NorStore`):** Log-structured per-block sector slots
  with two-phase `1 -> 0` atomic commit metadata, monotonic 64-bit sequence
  numbers, CRC32 payload & header protection, bounded L2P table or direct-mapped
  sector cache, dynamic + static wear-leveling, and power-fail recovery.
- **NAND block-mapped FTL (`NandStore`):** Strict sequential page-programming
  copy-on-write block store with OOB/spare atomic generation commits, factory
  and runtime Bad-Block Table (`BadBlockTable`) with optional dual-slot BBT
  persistence, pluggable `EccHook` + built-in Hamming SEC-DED `SoftwareEcc`,
  read-disturb scrubbing, and dynamic + static wear-leveling.
- **C ABI (`inc/ra8_zig_levelx.h`):** Freestanding `libra8_zig_levelx.a` seam
  compatible with `ra8_fs_backend`, `ra8_cache_store`, and `ra8_ftl`.

## Verification

```bash
cd libs/ra8_zig_levelx
zig build test
zig build -Dtarget=thumb-freestanding-eabihf -Dcpu=cortex_m85 -Doptimize=ReleaseSmall
```
