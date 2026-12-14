> **Status: RETIRED (RA8FW-1639)** -- Upstream SOUP removed from `build.zig.zon` / `apps/shared_libs/third_party/` and replaced by first-party `libs/ra8_zig_levelx`.

# SOUP Justification: Eclipse LevelX

Per IEC 61508-3 Section 7.4.2.12 and DO-178C Section 12.1.4, this document
records the qualification basis for accepting Eclipse LevelX into this
firmware as Software Of Unknown Provenance (SOUP).

## Component identity

- **Name**: Eclipse LevelX (formerly Azure RTOS LevelX)
- **Version**: 6.5.0 (per `common/inc/lx_api.h` LEVELX_MAJOR / MINOR /
  PATCH macros).
- **Upstream URL**: https://github.com/eclipse-threadx/levelx
- **Local path**: none. Pinned in `build.zig.zon` as the upstream tarball
  (url + Zig content hash) and fetched into the Zig package cache by
  `tests/zig_build_graph/middleware_soup.zig`.

## Provenance

- **Origin**: Eclipse Foundation, Eclipse ThreadX top-level project
  (donated by Microsoft from Azure RTOS in 2024).
- **License**: MIT (`LICENSE.txt`, "Copyright (c) 2024 - present Microsoft
  Corporation").
- **How it enters the build**: the upstream Eclipse LevelX tarball at release
  tag `v6.5.0.202601_rel`, commit `a46b74fb8aa133796ccbc13e7902cb8bb818e12f`,
  pinned by Zig content hash in `build.zig.zon`. Until 2026-10-02
  it was a vendored copy; all 84 of its source files were byte-identical to
  that commit, and the only local edit (a `.gitattributes` macro block) does
  not exist in the tarball tree we build from.

## Use case in this firmware

- NOR-flash wear-levelling layer over the on-board Octo-SPI flash. It is
  built in two mutually exclusive modes and both are consumed:
  - **ThreadX-coupled** (`tests/zig_build_graph/middleware_soup.zig`). `threadx_levelx_demo` drives
    the LevelX NOR API directly with no filesystem above it, while
    `threadx_fs_demo` and `threadx_fs_levelx_demo` mount a first-party
    `ra8_fs` FAT volume on LevelX through the block-device backend
    (`port/levelx/src/lx_fs_backend.c`). All three live under
    `examples/ek_ra8d2/hw_validated/hil/`. (Before `ra8_fs` the two storage demos
    mounted the vendored FileX here instead; FileX is retired.)
  - **Standalone** (`tests/zig_build_graph/middleware_soup.zig`, built with
    `LX_STANDALONE_ENABLE`): no ThreadX in the graph at all. The
    first-party `libs/ra8_cache_store/` is built on this mode, and
    `examples/ek_ra8d2/hw_validated/hil/ra8_cache_store_demo` exercises
    it against a RAM-backed NOR driver.
- The board-facing driver shim is `port/levelx/src/lx_nor_driver_ra8_xspi.c`.
  Host unit tests compile the vendored NOR sources directly
  (`tests/tests/zig_build_graph/middleware_soup.zig`), so the component is exercised off-target
  as well.
- Integrity claim category: data-handling (logical-to-physical sector
  mapping, wear-level metadata).

## Qualification basis

Accepted as-is per IEC 61508-3 Section 7.4.2.12 and DO-178C Section
12.1.4:

- **Service history**: Express Logic LevelX has shipped in industrial
  flash-storage stacks since the mid-2010s.
- **Open-source community process**: Eclipse Foundation governance.
- **Bug tracker review**: Issues at
  https://github.com/eclipse-threadx/levelx/issues reviewed; no open
  advisories affect the demo usage.

## Risk mitigation

- The underlying flash driver shim is `port/levelx/src/lx_nor_driver_ra8_xspi.c`
  (with `port/levelx/src/lx_fs_backend.c` bridging `ra8_fs` above it where a
  filesystem is used), so LevelX sees a single block-device interface and the
  whole hardware-facing surface is first-party code held to the full project
  bar. It is **not** in `libs/ra8_fs/`, which contains no LevelX code.
- No longer demo-only: `libs/ra8_cache_store/` is a production-intent
  first-party library sitting on the standalone build. The demos remain the
  hardware-verification vehicle -- `threadx_levelx_demo` (`[lx] sector rw
  verified readback=1`) and the FAT-on-LevelX demo (now `threadx_fs_levelx_demo`,
  since ported from FileX to `ra8_fs`) were both verified
  live on 2026-06-10 per their `hil.conf` records -- and no safety-critical
  data is committed to NOR flash.

## Deviations / patches

None. The build uses the pinned upstream tarball as is, so there is nothing to
patch. While LevelX was vendored (prior to 2026-10-02) its one local
edit was a repository-hygiene change to `.gitattributes`: commit `368072a1a`
dropped two `[attr]` macro blocks that git only honours in the top-level
`.gitattributes`. No shipped source was ever changed, and that file is not part
of the tree the build compiles.

## Last review date

- Reviewed: 2026-05-02
- Use case + risk mitigation re-verified against the tree and corrected:
  2026-08-04. The driver shim was recorded in `libs/ra8_fs/`, which
  holds no LevelX code, and the standalone / `ra8_cache_store` path was
  missing entirely.
- Expected re-review by: 2027-05-02
