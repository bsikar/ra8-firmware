# ra8_posix

Host-side POSIX adapters binding the portable `libs/core/if` filesystem and
`libs/core/ra8_io` stream seams onto a root-confined host directory, allowing host
tools and unit tests to exercise the same storage interfaces as target
firmware. See [`libs/README.md`](../../README.md) and
[`docs/ARCH_HOSTED.md`](../../../docs/ARCH_HOSTED.md).

## Modules (`src/`)

- `root.zig`, `host.zig`, `host_impl.zig` -- Package entry and host binding glue.
- `fs_posix_bind.zig`, `fs_posix_entry.zig`, `fs_posix_ops.zig`, `fs_posix_stream.zig` -- Root-confined `fw_if_fs` POSIX implementation.
- `io_stream_posix.zig`, `io_stream_posix_impl.zig` -- POSIX stream adapter over host file descriptors.
