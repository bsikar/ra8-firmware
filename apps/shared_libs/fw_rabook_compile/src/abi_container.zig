//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI export for `fw_rabook_container_write` (`inc/fw_rabook_container.h`).

const t = @import("rabook_types");
const impl = @import("fw_rabook_container.zig");

pub export fn fw_rabook_container_write(
    read_opt: ?t.FlatReadFn,
    read_ctx: ?*anyopaque,
    flat_len: u32,
    chunk_bytes: u32,
    write_at_opt: ?t.WriteAtFn,
    write_ctx: ?*anyopaque,
    ws_opt: ?*t.ContainerWorkspace,
    out_len_opt: ?*u64,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_container_write(read_opt, read_ctx, flat_len, chunk_bytes, write_at_opt, write_ctx, ws_opt, out_len_opt);
}
