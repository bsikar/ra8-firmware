# fw_fs

First-party FAT12/FAT16/FAT32 and exFAT filesystem (read/write, LFN, rename,
unlink, truncate, timestamps, labels, free-space accounting, formatter, and
read-only fsck) over a caller-supplied block-device seam. See
[`libs/README.md`](../../README.md) for repo build/test conventions.

## Key Behavioral Invariants

- **Zero allocation:** Static sector arena, single-sector FAT cache, and fixed
  mount/file slot tables; exhausting a slot returns an error.
- **OS-agnostic locking:** Single-threaded by default; call `ra8_fs_set_lock()`
  to install caller-supplied acquire/release hooks.
- **Read-only fsck:** `ra8_fs_check()` never modifies an inconsistent volume
  without a journal.
- **Strict UTF-8 / UTF-16LE:** Malformed UTF-8 is rejected; case folding uses
  the canonical Microsoft up-case table matching exFAT `NameHash`.
- **Default timestamp:** Defaults to `1980-01-01` (legal FAT epoch) when no
  clock is injected.
- **Mount probe order:** LBA 0 superfloppy -> MBR partition 0 -> GPT via `0xEE`
  protective entry (or an explicit partition index).
- **Size limits:** 64-bit on exFAT; 4 GiB enforced on FAT12/16/32. Sector sizes
  above 512 B and volumes above 2 TiB are host-test verified only.

## `fw_fs` vs `ra8_io`

Call `fw_fs` directly when you hold a block device and want a filesystem on it.
Use `ra8_io` VFS (`ra8_io_vfs_open()`) when you want named mount points and
caching over `ra8_io_blockdev_as_fs_backend()`.
