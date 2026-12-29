# fw_ftl -- `fw_ftl` vs `ra8_wear_level`

Two first-party wear-leveling layers split by storage medium (see
[`libs/README.md`](../../README.md)):

| | `fw_ftl` | `ra8_wear_level` |
|---|---|---|
| Medium | On-chip MRAM / data flash | External MX25LM512 Octo-SPI NOR / NAND |
| Sits under | `ra8_io` / `fw_fs` | `fw_fs` or raw (`fw_cache_store`) |
| Role | Wraps erase-before-write `ra8_io_blockdev_t` into free-overwrite blocks | Sector-mapped NOR and block-mapped NAND FTL (`NorStore` / `NandStore`) |

Choose by medium: on-chip MRAM uses `fw_ftl`; external Octo-SPI flash uses
[`libs/drivers/ra8_wear_level`](../../drivers/ra8_wear_level/README.md). Neither stacks on the
other.
