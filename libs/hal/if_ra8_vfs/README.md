# libs/hal/if_ra8_vfs

Composition-root adapter binding a mounted `ra8_io_vfs` volume into the
portable `libs/core/if` filesystem facade (`fw_fs_ra8_vfs_init()`), so portable
consumers use plain paths (`/books/a.cbz`) without seeing mount prefixes or
storage media. See [`libs/README.md`](../../README.md) and
[`libs/core/if/README.md`](../../core/if/README.md).

## Contract

- **One mount, one facade:** Prepends `<name>:` internally and never leaks the
  mount prefix back out.
- **Bounded paths & zero allocation:** Caller owns `fw_fs_ra8_vfs_state_t`;
  oversized paths return an error rather than truncating.
- **Non-reentrant:** Serialization belongs to the caller.
- **No symlinks:** Lexical path guard runs before open.
- **Staged transactions:** Writes to `TX<hex6>.TMP` and renames into a new
  destination (rejects replacing an existing file; no durable sync claim).
- **Surface:** `src/fw_if_fs_ra8_vfs.zig` owns the public ABI boundary and
  `src/internal/root.zig` holds pure adapter logic (`ra8_err_t` codes).
