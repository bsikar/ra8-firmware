//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-vs-device byte-identity gate for the default colour raster path.

const std = @import("std");
const testing = std.testing;
const c = @import("c");
const rabook_compile = @import("fw_rabook_compile");

const k_cp_stb_arena_bytes: usize = 256 * 1024;
const k_cp_stb_grey: c_int = 1;

var s_cp_arena: [k_cp_stb_arena_bytes]u8 = @splat(0);
var s_cp_packed: [c.k_color_golden_len]u8 = @splat(0);

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

test "color fixture metadata is well-formed" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    try testing.expectEqual(@as(usize, c.k_color_src_png_len), c.s_color_src_png.len);
    try testing.expectEqual(@as(usize, c.k_color_golden_len), c.s_color_golden.len);
    try testing.expectEqual(@as(u8, 0x89), c.s_color_src_png[0]);
    try testing.expect(c.s_color_golden_sha256[0] != 0);
}

test "color parity matches host" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const sha_span = std.mem.span(@as([*:0]const u8, @ptrCast(&c.s_color_golden_sha256)));
    try testing.expectEqual(@as(usize, 64), sha_span.len);

    var arena = c.ra8_img_arena_t{ .base = &s_cp_arena, .cap = s_cp_arena.len };
    c.ra8_img_arena_bind(&arena);
    defer c.ra8_img_arena_unbind();

    var w: c_int = 0;
    var h: c_int = 0;
    var comp: c_int = 0;
    const px = c.stbi_load_from_memory(&c.s_color_src_png, c.k_color_src_png_len, &w, &h, &comp, k_cp_stb_grey);
    try testing.expect(px != null);
    defer c.stbi_image_free(px);

    try testing.expectEqual(@as(c_int, c.k_color_img_w), w);
    try testing.expectEqual(@as(c_int, c.k_color_img_h), h);

    var n: u32 = 0;
    const err = rabook_compile.abi.fw_rabook_gray4_encode(px, c.k_color_img_w, c.k_color_img_h, &s_cp_packed, s_cp_packed.len, &n);
    try testing.expectEqual(c.k_ra8_ok, err);
    try testing.expectEqual(@as(u32, c.k_color_golden_len), n);
    try testing.expectEqualSlices(u8, c.s_color_golden[0..c.k_color_golden_len], s_cp_packed[0..c.k_color_golden_len]);
}
