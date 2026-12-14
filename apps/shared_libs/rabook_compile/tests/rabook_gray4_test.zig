const std = @import("std");
const c = @import("c");
const rabook_compile = @import("rabook_compile");
const testing = std.testing;

const k_t_src_small_w: u16 = 100;
const k_t_src_small_h: u16 = 50;
const k_t_cap_generous: u16 = 200;
const k_t_cap_edge: u16 = 1600;
const k_t_fit_h: u16 = 900;
const k_t_land_w: u16 = 3200;
const k_t_land_h: u16 = 1800;
const k_t_port_w: u16 = 800;
const k_t_port_h: u16 = 2400;
const k_t_extreme_edge: u16 = 10000;

const k_t_dim_poison: u16 = 42;
const k_t_size_poison: u32 = 99;

const k_t_pack_0_1: u8 = 0x05;
const k_t_pack_2_3: u8 = 0x23;
const k_t_pack_8_pad: u8 = 0x80;
const k_t_pack_15_pad: u8 = 0xF0;
const k_t_pack_15_15: u8 = 0xFF;

const k_t_px_tl: u8 = 10;
const k_t_px_tr: u8 = 20;
const k_t_px_bl: u8 = 30;
const k_t_px_br: u8 = 40;
const k_t_px_sample2: u8 = 128;

fn internalLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

test "rabook_gray4: dims no scale when within max_edge" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = 0;
    var oh: u16 = 0;
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_src_small_w, k_t_src_small_h, k_t_cap_generous, &ow, &oh);
    try testing.expectEqual(k_t_src_small_w, ow);
    try testing.expectEqual(k_t_src_small_h, oh);
}

test "rabook_gray4: dims exact max_edge passes unchanged" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = 0;
    var oh: u16 = 0;
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_cap_edge, k_t_fit_h, k_t_cap_edge, &ow, &oh);
    try testing.expectEqual(k_t_cap_edge, ow);
    try testing.expectEqual(k_t_fit_h, oh);
}

test "rabook_gray4: dims 2x landscape scale down" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = 0;
    var oh: u16 = 0;
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_land_w, k_t_land_h, k_t_cap_edge, &ow, &oh);
    try testing.expectEqual(k_t_cap_edge, ow);
    try testing.expectEqual(k_t_fit_h, oh);
}

test "rabook_gray4: dims portrait scale down" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = 0;
    var oh: u16 = 0;
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_port_w, k_t_port_h, k_t_cap_edge, &ow, &oh);
    try testing.expect(oh <= k_t_cap_edge);
    try testing.expect(ow >= 1);
}

test "rabook_gray4: dims null out ptr leaves values unchanged" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = k_t_dim_poison;
    var oh: u16 = k_t_dim_poison;
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_src_small_w, k_t_src_small_w, k_t_cap_generous, null, &oh);
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_src_small_w, k_t_src_small_w, k_t_cap_generous, &ow, null);
    try testing.expectEqual(k_t_dim_poison, ow);
    try testing.expectEqual(k_t_dim_poison, oh);
}

test "rabook_gray4: dims zero src_w yields (0,0)" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = @intCast(k_t_size_poison);
    var oh: u16 = @intCast(k_t_size_poison);
    rabook_compile.abi.ra8_rabook_gray4_output_dims(0, k_t_src_small_w, k_t_cap_generous, &ow, &oh);
    try testing.expectEqual(@as(u16, 0), ow);
    try testing.expectEqual(@as(u16, 0), oh);
}

test "rabook_gray4: dims zero src_h yields (0,0)" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = @intCast(k_t_size_poison);
    var oh: u16 = @intCast(k_t_size_poison);
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_src_small_w, 0, k_t_cap_generous, &ow, &oh);
    try testing.expectEqual(@as(u16, 0), ow);
    try testing.expectEqual(@as(u16, 0), oh);
}

test "rabook_gray4: dims zero max_edge yields (0,0)" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = @intCast(k_t_size_poison);
    var oh: u16 = @intCast(k_t_size_poison);
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_src_small_w, k_t_src_small_h, 0, &ow, &oh);
    try testing.expectEqual(@as(u16, 0), ow);
    try testing.expectEqual(@as(u16, 0), oh);
}

test "rabook_gray4: dims degenerate width clamped up to 1" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = 0;
    var oh: u16 = 0;
    rabook_compile.abi.ra8_rabook_gray4_output_dims(1, k_t_extreme_edge, 2, &ow, &oh);
    try testing.expectEqual(@as(u16, 1), ow);
    try testing.expectEqual(@as(u16, 2), oh);
}

test "rabook_gray4: dims degenerate height clamped up to 1" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var ow: u16 = 0;
    var oh: u16 = 0;
    rabook_compile.abi.ra8_rabook_gray4_output_dims(k_t_extreme_edge, 1, 2, &ow, &oh);
    try testing.expectEqual(@as(u16, 2), ow);
    try testing.expectEqual(@as(u16, 1), oh);
}

test "rabook_gray4: encode exact palette 4px" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const pixels = [_]u8{ 0, 17, 34, 51 };
    var out: [2]u8 = @splat(0);
    var out_size: u32 = 0;
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray4_encode(&pixels, 4, 1, &out, out.len, &out_size));
    try testing.expectEqual(@as(u32, 2), out_size);
    try testing.expectEqual(@as(u8, 0x01), out[0]);
    try testing.expectEqual(k_t_pack_2_3, out[1]);
}

test "rabook_gray4: encode odd pixel count" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const pixels = [_]u8{ 0, 85, 255 };
    var out: [2]u8 = @splat(0);
    var out_size: u32 = 0;
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray4_encode(&pixels, 3, 1, &out, out.len, &out_size));
    try testing.expectEqual(@as(u32, 2), out_size);
    try testing.expectEqual(k_t_pack_0_1, out[0]);
    try testing.expectEqual(k_t_pack_15_pad, out[1]);
}

test "rabook_gray4: encode single pixel" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const pixel: u8 = 128;
    var out: [1]u8 = @splat(0);
    var out_size: u32 = 0;
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray4_encode(&pixel, 1, 1, &out, out.len, &out_size));
    try testing.expectEqual(@as(u32, 1), out_size);
    try testing.expectEqual(k_t_pack_8_pad, out[0]);
}

test "rabook_gray4: encode 0 pixels returns 0 bytes" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var dummy: [1]u8 = @splat(0);
    var out_size: u32 = k_t_size_poison;
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray4_encode(&dummy, 0, 0, &dummy, dummy.len, &out_size));
    try testing.expectEqual(@as(u32, 0), out_size);
}

test "rabook_gray4: encode buffer too small returns no_mem" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const pixels = [_]u8{ 0, 255, 128, 64 };
    var out: [1]u8 = @splat(0);
    var out_size: u32 = 0;
    try testing.expectEqual(c.k_ra8_err_no_mem, rabook_compile.abi.ra8_rabook_gray4_encode(&pixels, 4, 1, &out, 1, &out_size));
}

test "rabook_gray4: encode null src returns null_ptr" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var out: [4]u8 = @splat(0);
    var out_size: u32 = 0;
    try testing.expectEqual(c.k_ra8_err_null_ptr, rabook_compile.abi.ra8_rabook_gray4_encode(null, 4, 1, &out, out.len, &out_size));
}

test "rabook_gray4: encode near-white pixels saturate to 15" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const pixels = [_]u8{ 255, 254, 253 };
    var out: [2]u8 = @splat(0);
    var out_size: u32 = 0;
    _ = rabook_compile.abi.ra8_rabook_gray4_encode(&pixels, 3, 1, &out, out.len, &out_size);
    try testing.expectEqual(k_t_pack_15_15, out[0]);
    try testing.expectEqual(k_t_pack_15_pad, out[1]);
}

test "rabook_gray4: gray8 encode copies verbatim" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const pixels = [_]u8{ 0, 17, 128, 255 };
    var out: [4]u8 = @splat(0);
    var out_size: u32 = 0;
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray8_encode(&pixels, 4, 1, &out, out.len, &out_size));
    try testing.expectEqual(@as(u32, 4), out_size);
    try testing.expectEqualSlices(u8, &pixels, &out);
}

test "rabook_gray4: gray8 encode 0 pixels returns 0 bytes" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var dummy: [1]u8 = @splat(0);
    var out_size: u32 = k_t_size_poison;
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray8_encode(&dummy, 0, 0, &dummy, dummy.len, &out_size));
    try testing.expectEqual(@as(u32, 0), out_size);
}

test "rabook_gray4: gray8 encode buffer too small returns no_mem" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const pixels = [_]u8{ 0, 255, 128, 64 };
    var out: [1]u8 = @splat(0);
    var out_size: u32 = 0;
    try testing.expectEqual(c.k_ra8_err_no_mem, rabook_compile.abi.ra8_rabook_gray8_encode(&pixels, 4, 1, &out, 1, &out_size));
}

test "rabook_gray4: gray8 encode null src returns null_ptr" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var out: [4]u8 = @splat(0);
    var out_size: u32 = 0;
    try testing.expectEqual(c.k_ra8_err_null_ptr, rabook_compile.abi.ra8_rabook_gray8_encode(null, 4, 1, &out, out.len, &out_size));
}

test "rabook_gray4: downscale identity 2x2" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const src = [_]u8{ 10, 20, 30, 40 };
    var dst: [4]u8 = @splat(0);
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray4_downscale(&src, 2, 2, &dst, 2, 2));
    try testing.expectEqual(k_t_px_tl, dst[0]);
    try testing.expectEqual(k_t_px_tr, dst[1]);
    try testing.expectEqual(k_t_px_bl, dst[2]);
    try testing.expectEqual(k_t_px_br, dst[3]);
}

test "rabook_gray4: downscale 4x1 -> 2x1 horizontal" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const src = [_]u8{ 0, 64, 128, 192 };
    var dst: [2]u8 = @splat(0);
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray4_downscale(&src, 4, 1, &dst, 2, 1));
    try testing.expectEqual(@as(u8, 0), dst[0]);
    try testing.expectEqual(k_t_px_sample2, dst[1]);
}

test "rabook_gray4: downscale null ptrs" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    var buf: [4]u8 = @splat(0);
    try testing.expectEqual(c.k_ra8_err_null_ptr, rabook_compile.abi.ra8_rabook_gray4_downscale(null, 2, 2, &buf, 2, 2));
    try testing.expectEqual(c.k_ra8_err_null_ptr, rabook_compile.abi.ra8_rabook_gray4_downscale(&buf, 2, 2, null, 2, 2));
}

test "rabook_gray4: downscale dst_w=0 returns invalid_arg" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const src = [_]u8{ 1, 2, 3, 4 };
    var dst: [1]u8 = @splat(0);
    try testing.expectEqual(c.k_ra8_err_invalid_arg, rabook_compile.abi.ra8_rabook_gray4_downscale(&src, 2, 2, &dst, 0, 1));
}

test "rabook_gray4: downscale zero src_w zeroes dst" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const src = [_]u8{1};
    var dst: [4]u8 = @splat(k_t_pack_15_15);
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray4_downscale(&src, 0, 2, &dst, 2, 2));
    try testing.expectEqual(@as(u8, 0), dst[0]);
    try testing.expectEqual(@as(u8, 0), dst[1]);
}

test "rabook_gray4: downscale dst_h=0 returns invalid_arg" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const src = [_]u8{ 1, 2, 3, 4 };
    var dst: [1]u8 = @splat(0);
    try testing.expectEqual(c.k_ra8_err_invalid_arg, rabook_compile.abi.ra8_rabook_gray4_downscale(&src, 2, 2, &dst, 1, 0));
}

test "rabook_gray4: downscale zero src_h zeroes dst" {
    _ = c.ra8_log_set_byte_sink(internalLogSink, null);
    const src = [_]u8{1};
    var dst: [4]u8 = @splat(k_t_pack_15_15);
    try testing.expectEqual(c.k_ra8_ok, rabook_compile.abi.ra8_rabook_gray4_downscale(&src, 2, 0, &dst, 2, 2));
    try testing.expectEqual(@as(u8, 0), dst[0]);
    try testing.expectEqual(@as(u8, 0), dst[1]);
}
