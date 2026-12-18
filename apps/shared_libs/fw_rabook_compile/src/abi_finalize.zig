//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `fw_rabook_finalize*`.

const t = @import("rabook_types");
const impl = @import("fw_rabook_finalize.zig");

pub export fn fw_rabook_finalize_stream(
    ctx_opt: ?*const t.Ctx,
    image_read: ?t.ImageReadFn,
    image_ctx: ?*anyopaque,
    write_opt: ?t.WriteFn,
    write_ctx: ?*anyopaque,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_len_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_finalize_stream(ctx_opt, image_read, image_ctx, write_opt, write_ctx, scratch, scratch_cap, out_len_opt);
}

pub export fn fw_rabook_finalize(
    ctx_opt: ?*t.Ctx,
    out_blob_opt: ?*?[*]const u8,
    out_len_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_finalize(ctx_opt, out_blob_opt, out_len_opt);
}
