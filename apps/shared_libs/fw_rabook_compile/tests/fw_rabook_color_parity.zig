//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-vs-device byte-identity gate for the default colour raster path.

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const fw_imgdec = @import("fw_imgdec");

const rabook_compile = @import("fw_rabook_compile");
const fx = @import("rabook_color_parity_fixture.zig");

const k_cp_stb_arena_bytes: usize = 256 * 1024;
var s_cp_gray: [fx.k_color_img_w * fx.k_color_img_h]u8 = @splat(0);

var s_cp_arena: [k_cp_stb_arena_bytes]u8 = @splat(0);
var s_cp_packed: [fx.k_color_golden_len]u8 = @splat(0);

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

test "color fixture metadata is well-formed" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try testing.expectEqual(@as(usize, fx.k_color_src_png_len), fx.s_color_src_png.len);
    try testing.expectEqual(@as(usize, fx.k_color_golden_len), fx.s_color_golden.len);
    try testing.expectEqual(@as(u8, 0x89), fx.s_color_src_png[0]);
    try testing.expect(fx.s_color_golden_sha256[0] != 0);
}

test "color parity matches host" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    try testing.expectEqual(@as(usize, 64), fx.s_color_golden_sha256.len);

    var scratch = fw_imgdec.codec.ScratchArena.init(&s_cp_arena);
    const decoded = try fw_imgdec.codec.decode(
        fx.s_color_src_png[0..fx.k_color_src_png_len],
        &scratch,
        &s_cp_gray,
        .{ .pixel_format = .gray8 },
    );

    try testing.expectEqual(@as(u32, fx.k_color_img_w), decoded.width);
    try testing.expectEqual(@as(u32, fx.k_color_img_h), decoded.height);

    var n: u32 = 0;
    const err = rabook_compile.abi.fw_rabook_gray4_encode(&s_cp_gray, fx.k_color_img_w, fx.k_color_img_h, &s_cp_packed, s_cp_packed.len, &n);
    try testing.expectEqual(fw_core.err.k_ra8_ok, err);
    try testing.expectEqual(@as(u32, fx.k_color_golden_len), n);
    try testing.expectEqualSlices(u8, fx.s_color_golden[0..fx.k_color_golden_len], s_cp_packed[0..fx.k_color_golden_len]);
}
