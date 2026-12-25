# ra8_wear_level

First-party freestanding NOR/NAND flash wear-leveling block store (`RA8FW-1611`;
see [`libs/README.md`](../README.md) and
[`libs/core/fw_ftl/README.md`](../fw_ftl/README.md) for medium selection):

- **Zero heap:** All mapping caches, erase-count arrays, bad-block tables, and
  scratch buffers are caller-supplied bounded slices.
- **NOR FTL (`NorStore`):** Log-structured sector slots, two-phase `1 -> 0`
  atomic commits, 64-bit monotonic sequences, CRC-32 protection, dynamic/static
  wear-leveling, and power-fail recovery.
- **NAND FTL (`NandStore`):** Sequential copy-on-write page programming, OOB
  generation commits, dual-slot `BadBlockTable`, pluggable `EccHook` + built-in
  Hamming SEC-DED `SoftwareEcc`, and read-disturb scrubbing.
- **Handle API (`src/levelx_api.zig`):** `fw_lx_nor_*` / `fw_lx_nand_*`
  functions over caller-owned arenas.
