<!--
Copyright (c) 2026 Brighton Sikarskie
SPDX-License-Identifier: MIT
-->

# import_reader

The self-contained-appliance flow from the on-import compiler: drop a raw
`.epub` on the SD card and the device just works. The first open compiles the
book **once** into the flat, execute-in-place `RABOOK1` format and caches it on
the card; every later open takes the cached path.

The card's existing FAT volume is **mounted, never reformatted**, so the source
`.epub` survives. The importer keys its cache entry by the source CRC-32,
compiles through the production adapter -- which streams the source through a
bounded `fw_vmem` page cache rather than a whole-file load buffer -- and
writes the result crash-safely (temp plus rename) alongside a freshness marker. A
second open of the same source matches the marker and returns the cached path
**without invoking the compiler seam at all**. The app then reads the cached
`.rabook` back, validates the bare blob, and walks it.

Reaching it needs a microSD in a Pmod2 microSD adapter over `ra8_sdmmc_spi`
(SCI0 Simple-SPI). If `BOOK.EPB` is absent on the mounted card, `import_reader`
self-provisions the deterministic fixture from `src/fixture.zig` (formatting
FAT32 only if no valid FAT filesystem is present) and resets `BOOK.rabook*`
cache files before running the miss->compile->cache->hit flow.

## Notes

- The cache uses the library's current **root-level 8.3** name layout.
  `ra8_fs_mkdir` has since landed, so a dedicated `/RABOOK/` subdirectory is no
  longer blocked on FAT subdirectory writes; adopting that optional layout is
  simply outside this example's current scope.
- The compile working arenas live in external SDRAM -- the conversion-arena
  tenant of `fw_mem` -- and are sized here for a small text book. An
  image-heavy book needs the much larger budget the issue specifies.
