# ra8_io

Central `[Ring 4 / PAL]` peripheral-agnostic I/O fabric over swappable
backends: 512-byte LBA block devices, SPI/I2C controller buses, targetable
streams, a VFS mount table, filesystem format bindings, and a page/block cache
(content compression lives separately in `libs/codecs/fw_compress/`). See
[`libs/README.md`](../../README.md) and [`docs/PORTS.md`](../../../docs/PORTS.md).

<img src="../../../docs/diagrams/io_fabric.svg" alt="I/O fabric coupling map: ra8_io, libs/core/if seams, fw_fs, and storage/bus adapters" width="100%">

## Design Seams

- **Block fabric vs byte cache source:** `ra8_io_blockdev` (Ring 4, 512-byte
  R/W/erase) and `fw_mem`'s `ra8_vsource` (Ring 2, read-only byte offset) stay
  separate to preserve downward ring ordering
  ([`docs/RING_AND_WORLD.md`](../../../docs/RING_AND_WORLD.md)). Use the Ring 4 ->
  Ring 2 `blockdev_vsource` adapter to feed a block device into the page cache
  with zero-malloc bounce buffering.
- **Twin peripheral buses:** Wraps RA8D2's dual SPI (`SPI_B` / `SCI` Simple-SPI)
  and dual I2C (`RIIC` / `I3C` I2C-compat) blocks behind uniform transfer
  handles (bus bring-up stays with the caller). Ring-3 device drivers take the
  narrow `ra8_spi_bus_ops_t` / `ra8_i2c_bus_ops_t` seams filled by
  `ra8_io_spi_bus_as_ops()` / `ra8_io_i2c_bus_as_ops()`.
