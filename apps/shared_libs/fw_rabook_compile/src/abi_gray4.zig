//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `fw_rabook_gray4_*` / `fw_rabook_gray8_encode`.

const t = @import("rabook_types");
const impl = @import("fw_rabook_gray4.zig");

pub export fn fw_rabook_gray4_output_dims(
    src_w: u16,
    src_h: u16,
    max_edge: u16,
    out_w_opt: ?*u16,
    out_h_opt: ?*u16,
) callconv(.c) void {
    impl.fw_rabook_gray4_output_dims(src_w, src_h, max_edge, out_w_opt, out_h_opt);
}

pub export fn fw_rabook_gray4_downscale(
    src_opt: ?[*]const u8,
    src_w: u16,
    src_h: u16,
    dst_opt: ?[*]u8,
    dst_w: u16,
    dst_h: u16,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_gray4_downscale(src_opt, src_w, src_h, dst_opt, dst_w, dst_h);
}

pub export fn fw_rabook_gray4_encode(
    gray_opt: ?[*]const u8,
    w: u16,
    h: u16,
    out_opt: ?[*]u8,
    out_cap: u32,
    out_size_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_gray4_encode(gray_opt, w, h, out_opt, out_cap, out_size_opt);
}

pub export fn fw_rabook_gray8_encode(
    gray_opt: ?[*]const u8,
    w: u16,
    h: u16,
    out_opt: ?[*]u8,
    out_cap: u32,
    out_size_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_gray8_encode(gray_opt, w, h, out_opt, out_cap, out_size_opt);
}
