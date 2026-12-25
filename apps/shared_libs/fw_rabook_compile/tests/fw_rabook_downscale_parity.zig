//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-vs-device byte-identity gate for the downscale + gray4 raster path.

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const rabook_compile = @import("fw_rabook_compile");
const fx = @import("rabook_downscale_parity_fixture.zig");

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

test "downscale fixture metadata is well-formed" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try testing.expectEqual(@as(usize, fx.k_ds_src_w) * fx.k_ds_src_h, fx.s_ds_src.len);
    try testing.expectEqual(@as(usize, fx.k_ds_golden_len), fx.s_ds_golden.len);
    try testing.expect(fx.s_ds_golden_sha256[0] != 0);
}

test "downscale parity matches host" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try testing.expectEqual(@as(usize, 64), fx.s_ds_golden_sha256.len);

    var ow: u16 = 0;
    var oh: u16 = 0;
    rabook_compile.abi.fw_rabook_gray4_output_dims(fx.k_ds_src_w, fx.k_ds_src_h, fx.k_ds_max_edge, &ow, &oh);
    try testing.expectEqual(fx.k_ds_out_w, ow);
    try testing.expectEqual(fx.k_ds_out_h, oh);

    var gray: [fx.k_ds_out_w * fx.k_ds_out_h]u8 = @splat(0);
    var err = rabook_compile.abi.fw_rabook_gray4_downscale(&fx.s_ds_src, fx.k_ds_src_w, fx.k_ds_src_h, &gray, ow, oh);
    try testing.expectEqual(fw_core.err.k_ra8_ok, err);

    var packed_buf: [fx.k_ds_golden_len]u8 = @splat(0);
    var n: u32 = 0;
    err = rabook_compile.abi.fw_rabook_gray4_encode(&gray, ow, oh, &packed_buf, packed_buf.len, &n);
    try testing.expectEqual(fw_core.err.k_ra8_ok, err);
    try testing.expectEqual(@as(u32, fx.k_ds_golden_len), n);
    try testing.expectEqualSlices(u8, fx.s_ds_golden[0..fx.k_ds_golden_len], packed_buf[0..fx.k_ds_golden_len]);
}
