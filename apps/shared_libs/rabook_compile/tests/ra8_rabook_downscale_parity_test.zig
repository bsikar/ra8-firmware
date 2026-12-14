//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-vs-device byte-identity gate for the downscale + gray4 raster path.

const std = @import("std");
const testing = std.testing;
const c = @import("c");
const rabook_compile = @import("rabook_compile");

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

test "downscale fixture metadata is well-formed" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    try testing.expectEqual(@as(usize, c.k_ds_src_w) * c.k_ds_src_h, c.s_ds_src.len);
    try testing.expectEqual(@as(usize, c.k_ds_golden_len), c.s_ds_golden.len);
    try testing.expect(c.s_ds_golden_sha256[0] != 0);
}

test "downscale parity matches host" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const sha_span = std.mem.span(@as([*:0]const u8, @ptrCast(&c.s_ds_golden_sha256)));
    try testing.expectEqual(@as(usize, 64), sha_span.len);

    var ow: u16 = 0;
    var oh: u16 = 0;
    rabook_compile.abi.ra8_rabook_gray4_output_dims(c.k_ds_src_w, c.k_ds_src_h, c.k_ds_max_edge, &ow, &oh);
    try testing.expectEqual(@as(u16, c.k_ds_out_w), ow);
    try testing.expectEqual(@as(u16, c.k_ds_out_h), oh);

    var gray: [c.k_ds_out_w * c.k_ds_out_h]u8 = @splat(0);
    var err = rabook_compile.abi.ra8_rabook_gray4_downscale(&c.s_ds_src, c.k_ds_src_w, c.k_ds_src_h, &gray, ow, oh);
    try testing.expectEqual(c.k_ra8_ok, err);

    var packed_buf: [c.k_ds_golden_len]u8 = @splat(0);
    var n: u32 = 0;
    err = rabook_compile.abi.ra8_rabook_gray4_encode(&gray, ow, oh, &packed_buf, packed_buf.len, &n);
    try testing.expectEqual(c.k_ra8_ok, err);
    try testing.expectEqual(@as(u32, c.k_ds_golden_len), n);
    try testing.expectEqualSlices(u8, c.s_ds_golden[0..c.k_ds_golden_len], packed_buf[0..c.k_ds_golden_len]);
}
