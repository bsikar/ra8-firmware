const std = @import("std");
const fw_core = @import("fw_core");
const fw_imgdec = @import("fw_imgdec");
const fw_jpeg = @import("fw_jpeg");
const rc = @import("fw_rabook_compile");
const testing = std.testing;

const k_test_codec_arena_bytes: u32 = 1024 * 1024;
const k_test_rgba_bytes: u32 = 256;
const k_test_gray_bytes: u32 = 64;
const k_test_encoded_bytes: u32 = 64;
const k_test_webp_dim: u16 = 8;
const k_test_bmp_dim: u16 = 2;

const k_test_bmp_header_bytes: u32 = 54;
const k_test_bmp_info_bytes: u32 = 40;
const k_test_bmp_planes: u32 = 1;
const k_test_bmp_bpp_rgb24: u32 = 24;
const k_test_dim_single: u32 = 1;
const k_test_dim_empty: u32 = 0;
const k_test_cap_overshoot: usize = 1;
const k_test_no_bytes: u32 = 0;
const k_test_arena_drained: u32 = 0;
const k_test_clamp_to_one: u16 = 1;
const k_test_gray4_pair_bytes: u32 = 2;

const k_bmp_off_magic_first: usize = 0;
const k_bmp_off_magic_second: usize = 1;
const k_bmp_off_pixel_data: usize = 10;
const k_bmp_off_info_size: usize = 14;
const k_bmp_off_width: usize = 18;
const k_bmp_off_height: usize = 22;
const k_bmp_off_planes: usize = 26;
const k_bmp_off_bpp: usize = 28;
const k_bmp_u16_bytes: u8 = 2;
const k_bmp_u32_bytes: u8 = 4;

const s_bmp = [_]u8{
    0x42, 0x4D, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00, 0x00, 0x00,
    0x28, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00,
    0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x13, 0x0B, 0x00, 0x00,
    0x13, 0x0B, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00,
    0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0x00, 0x00,
};

const s_riff_wave = [_]u8{
    'R', 'I', 'F', 'F', 0x24, 0x00, 0x00, 0x00,
    'W', 'A', 'V', 'E', 'f',  'm',  't',  ' ',
};

const s_webp_short = [_]u8{
    'R',  'I',  'F', 'F', 0x0c, 0x00,
    0x00, 0x00, 'W', 'E', 'B',
};

const s_webp = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x2C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56,
    0x50, 0x38, 0x4C, 0x1F, 0x00, 0x00, 0x00, 0x2F, 0x07, 0xC0, 0x01, 0x00, 0xCD,
    0x65, 0x44, 0xFF, 0x63, 0x17, 0x85, 0x28, 0x78, 0xFF, 0x03, 0x42, 0x02, 0xC2,
    0x14, 0xFF, 0x77, 0x6A, 0x0E, 0x0C, 0x48, 0xC4, 0x04, 0x80, 0xAD, 0x0D, 0x00,
};

var s_stb_arena: [k_test_codec_arena_bytes]u8 align(16) = @splat(0);
var s_webp_arena: [k_test_codec_arena_bytes]u8 align(16) = @splat(0);

var s_raster_rgba: [k_test_rgba_bytes]u8 = @splat(0);
var s_raster_gray: [k_test_gray_bytes]u8 = @splat(0);
var s_geometry_bmp: [k_test_bmp_header_bytes]u8 = @splat(0);
var s_encoded: [k_test_encoded_bytes]u8 = @splat(0);

fn internalFreshWorkspace(stb: *fw_imgdec.Scratch, webp: *fw_imgdec.Scratch) rc.fw_rabook_raster_workspace_t {
    stb.* = .{
        .base = &s_stb_arena,
        .cap = s_stb_arena.len,
        .offset = 0,
        .live = 0,
    };
    webp.* = .{
        .base = &s_webp_arena,
        .cap = s_webp_arena.len,
        .offset = 0,
        .live = 0,
    };
    return .{
        .stb_arena = stb,
        .webp_arena = webp,
        .rgba = &s_raster_rgba,
        .rgba_cap = s_raster_rgba.len,
        .gray = &s_raster_gray,
        .gray_cap = s_raster_gray.len,
    };
}

fn internalPutLe(out: []u8, value: u32, bytes: u8) void {
    for (0..bytes) |i| {
        const shift: u5 = @intCast(i * 8);
        out[i] = @truncate(value >> shift);
    }
}

fn internalBuildBmpHeader(width: u32, height: u32) void {
    @memset(&s_geometry_bmp, 0);
    s_geometry_bmp[k_bmp_off_magic_first] = 'B';
    s_geometry_bmp[k_bmp_off_magic_second] = 'M';
    internalPutLe(s_geometry_bmp[k_bmp_off_pixel_data..], k_test_bmp_header_bytes, k_bmp_u32_bytes);
    internalPutLe(s_geometry_bmp[k_bmp_off_info_size..], k_test_bmp_info_bytes, k_bmp_u32_bytes);
    internalPutLe(s_geometry_bmp[k_bmp_off_width..], width, k_bmp_u32_bytes);
    internalPutLe(s_geometry_bmp[k_bmp_off_height..], height, k_bmp_u32_bytes);
    internalPutLe(s_geometry_bmp[k_bmp_off_planes..], k_test_bmp_planes, k_bmp_u16_bytes);
    internalPutLe(s_geometry_bmp[k_bmp_off_bpp..], k_test_bmp_bpp_rgb24, k_bmp_u16_bytes);
}

fn internalExpectGeometryRejected(width: u32, height: u32) !void {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    got.encoded_size = std.math.maxInt(u32);
    internalBuildBmpHeader(width, height);
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_raster_encode(
        &s_geometry_bmp,
        s_geometry_bmp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_no_bytes, got.encoded_size);
    try testing.expectEqual(k_test_arena_drained, stb.live);
    try testing.expectEqual(k_test_arena_drained, stb.offset);
}

fn internalExpectRasterValidationErrors() !void {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    got.encoded_size = std.math.maxInt(u32);
    const bad = [_]u8{ 0x01, 0x02, 0x03 };
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_raster_encode(
        null,
        bad.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_arg, rc.fw_rabook_raster_encode(
        &bad,
        0,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_arg, rc.fw_rabook_raster_encode(
        &bad,
        bad.len,
        0,
        std.math.maxInt(u8),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_err_validation_failed, rc.fw_rabook_raster_encode(
        &bad,
        bad.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
}

fn internalExpectRasterCapacityErrors() !void {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    got.encoded_size = std.math.maxInt(u32);
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        1,
        &got,
    ));
    try testing.expectEqual(@as(u32, 0), got.encoded_size);

    ws.rgba_cap = 1;
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_raster_encode(
        &s_webp,
        s_webp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray8),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
}

fn internalExpectRasterError(
    encoded: [*]const u8,
    encoded_size: usize,
    workspace: *rc.fw_rabook_raster_workspace_t,
    result: *rc.fw_rabook_raster_result_t,
    expected: fw_core.err.ra8_err_t,
) !void {
    try testing.expectEqual(expected, rc.fw_rabook_raster_encode(
        encoded,
        encoded_size,
        0,
        @intCast(rc.t.k_book_pixfmt_gray8),
        workspace,
        &s_encoded,
        s_encoded.len,
        result,
    ));
}

test "rabook raster: BMP gray4 + clamp" {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_bmp_dim, got.width);
    try testing.expectEqual(k_test_bmp_dim, got.height);
    try testing.expectEqual(@as(u32, 2), got.encoded_size);
    try testing.expectEqual(@as(u8, 0x49), s_encoded[0]);
    try testing.expectEqual(@as(u8, 0x2F), s_encoded[1]);
    try testing.expectEqual(@as(u32, 0), stb.live);
    try testing.expectEqual(@as(u32, 0), stb.offset);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        1,
        @intCast(rc.t.k_book_pixfmt_gray8),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(@as(u16, 1), got.width);
    try testing.expectEqual(@as(u16, 1), got.height);
    try testing.expectEqual(@as(u32, 1), got.encoded_size);
    try testing.expectEqual(@as(u8, 76), s_encoded[0]);

    try testing.expectEqual(fw_core.err.k_ra8_err_validation_failed, rc.fw_rabook_raster_encode(
        &s_riff_wave,
        s_riff_wave.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_err_validation_failed, rc.fw_rabook_raster_encode(
        &s_webp_short,
        s_webp_short.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(@as(u32, 0), webp.live);
    try testing.expectEqual(@as(u32, 0), webp.offset);
}

test "rabook raster: WebP gray8 + arena drain" {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_raster_encode(
        &s_webp,
        s_webp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray8),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_webp_dim, got.width);
    try testing.expectEqual(k_test_webp_dim, got.height);
    try testing.expectEqual(k_test_gray_bytes, got.encoded_size);
    try testing.expectEqual(@as(u8, 0), s_encoded[0]);
    try testing.expectEqual(@as(u8, 11), s_encoded[1]);
    try testing.expectEqual(@as(u32, 0), webp.live);
    try testing.expectEqual(@as(u32, 0), webp.offset);
}

test "rabook raster: validation + capacity" {
    try internalExpectRasterValidationErrors();
    try internalExpectRasterCapacityErrors();
}

test "rabook raster: output pointer guards" {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    got.encoded_size = std.math.maxInt(u32);
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        null,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        null,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        null,
    ));
    try testing.expectEqual(std.math.maxInt(u32), got.encoded_size);
    try testing.expectEqual(k_test_arena_drained, stb.live);
}

test "rabook raster: downscale workspace faults" {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    got.encoded_size = std.math.maxInt(u32);
    ws.gray = null;
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        k_test_clamp_to_one,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_no_bytes, got.encoded_size);
    try testing.expectEqual(k_test_arena_drained, stb.live);

    ws = internalFreshWorkspace(&stb, &webp);
    ws.gray_cap = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        k_test_clamp_to_one,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_no_bytes, got.encoded_size);
    try testing.expectEqual(k_test_arena_drained, stb.live);
}

test "rabook raster: encoded capacity saturates" {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    const huge_cap: usize = @as(usize, std.math.maxInt(u32)) + k_test_cap_overshoot;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        huge_cap,
        &got,
    ));
    try testing.expectEqual(k_test_bmp_dim, got.width);
    try testing.expectEqual(k_test_bmp_dim, got.height);
    try testing.expectEqual(k_test_gray4_pair_bytes, got.encoded_size);
    try testing.expectEqual(k_test_arena_drained, stb.live);
}

test "rabook raster: stb entry guards" {
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    got.encoded_size = std.math.maxInt(u32);
    const oversized: usize = @as(usize, std.math.maxInt(c_int)) + k_test_cap_overshoot;
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_raster_encode(
        &s_bmp,
        oversized,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_no_bytes, got.encoded_size);

    ws = internalFreshWorkspace(&stb, &webp);
    ws.stb_arena = null;
    got = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    got.encoded_size = std.math.maxInt(u32);
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_raster_encode(
        &s_bmp,
        s_bmp.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_no_bytes, got.encoded_size);
    try testing.expectEqual(k_test_arena_drained, stb.live);
}

test "rabook raster: decoded geometry rejected" {
    try internalExpectGeometryRejected(k_test_dim_empty, k_test_dim_single);
    try internalExpectGeometryRejected(k_test_bmp_dim, k_test_dim_empty);
}

test "rabook raster: WebP decode faults" {
    const webp_header_only = [_]u8{
        0x52, 0x49, 0x46, 0x46, 0x04, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
    };
    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);
    got.encoded_size = std.math.maxInt(u32);
    try internalExpectRasterError(
        &webp_header_only,
        webp_header_only.len,
        &ws,
        &got,
        fw_core.err.k_ra8_err_validation_failed,
    );
    try testing.expectEqual(k_test_no_bytes, got.encoded_size);

    ws = internalFreshWorkspace(&stb, &webp);
    ws.webp_arena = null;
    try internalExpectRasterError(&s_webp, s_webp.len, &ws, &got, fw_core.err.k_ra8_err_no_mem);

    ws = internalFreshWorkspace(&stb, &webp);
    ws.rgba = null;
    try internalExpectRasterError(&s_webp, s_webp.len, &ws, &got, fw_core.err.k_ra8_err_no_mem);

    ws = internalFreshWorkspace(&stb, &webp);
    webp.cap = 0;
    try internalExpectRasterError(&s_webp, s_webp.len, &ws, &got, fw_core.err.k_ra8_err_validation_failed);
    try testing.expectEqual(k_test_no_bytes, got.encoded_size);
}

test "rabook raster: PNG, GIF, and JPEG via fw_imgdec_mux" {
    const png_bytes = [_]u8{
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02,
        0x08, 0x02, 0x00, 0x00, 0x00, 0xFD, 0xD4, 0x9A, 0x73, 0x00, 0x00, 0x00,
        0x19, 0x49, 0x44, 0x41, 0x54, 0x78, 0x01, 0x01, 0x0E, 0x00, 0xF1, 0xFF,
        0x00, 0xFF, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00,
        0xFF, 0x00, 0x2D, 0xE0, 0x05, 0xFB, 0xDF, 0xA2, 0xE5, 0x83, 0x00, 0x00,
        0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    };
    const gif_bytes = [_]u8{
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x02, 0x00, 0x02, 0x00, 0x81,
        0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF,
        0xFF, 0xFF, 0xFF, 0x2C, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x02,
        0x00, 0x00, 0x02, 0x03, 0x44, 0x34, 0x05, 0x00,
    };
    const k_jpg_w: u32 = 16;
    const k_jpg_h: u32 = 16;
    const k_jpg_rgb: u32 = 3;
    const k_jpg_px: u32 = k_jpg_w * k_jpg_h;
    const k_jpg_cap: u32 = 4096;
    const k_jpg_q: c_int = 95;
    const k_jpg_clamp: u16 = 8;
    const k_gray4_8x8: u32 = 32;
    const k_luma_err: i32 = 12;
    const k_png_red: u8 = 76;
    const k_png_white: u8 = 255;
    const k_png_blue: u8 = 28;
    const k_png_green: u8 = 149;

    var stb: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var webp: fw_imgdec.Scratch = std.mem.zeroes(fw_imgdec.Scratch);
    var ws = internalFreshWorkspace(&stb, &webp);
    var got: rc.fw_rabook_raster_result_t = std.mem.zeroes(rc.fw_rabook_raster_result_t);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_raster_encode(
        &png_bytes,
        png_bytes.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray8),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_bmp_dim, got.width);
    try testing.expectEqual(k_test_bmp_dim, got.height);
    try testing.expectEqual(@as(u32, 4), got.encoded_size);
    try testing.expectEqual(k_png_red, s_encoded[0]);
    try testing.expectEqual(k_png_white, s_encoded[1]);
    try testing.expectEqual(k_png_blue, s_encoded[2]);
    try testing.expectEqual(k_png_green, s_encoded[3]);
    try testing.expectEqual(@as(u32, 0), stb.live);
    try testing.expectEqual(@as(u32, 0), stb.offset);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_raster_encode(
        &gif_bytes,
        gif_bytes.len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray8),
        &ws,
        &s_encoded,
        s_encoded.len,
        &got,
    ));
    try testing.expectEqual(k_test_bmp_dim, got.width);
    try testing.expectEqual(k_test_bmp_dim, got.height);
    try testing.expectEqual(@as(u32, 4), got.encoded_size);
    try testing.expectEqual(k_png_red, s_encoded[0]);
    try testing.expectEqual(k_png_green, s_encoded[1]);
    try testing.expectEqual(@as(u32, 0), stb.live);
    try testing.expectEqual(@as(u32, 0), stb.offset);

    var rgb_in: [k_jpg_px * k_jpg_rgb]u8 = @splat(0);
    var jpeg_buf: [k_jpg_cap]u8 = @splat(0);
    var jpg_gray8: [k_jpg_px]u8 = @splat(0);
    for (0..k_jpg_h) |y| {
        for (0..k_jpg_w) |x| {
            const idx = ((y * k_jpg_w) + x) * k_jpg_rgb;
            rgb_in[idx + 0] = @truncate(x * 16);
            rgb_in[idx + 1] = @truncate(y * 16);
            rgb_in[idx + 2] = @truncate((x + y) * 8);
        }
    }
    var jpeg_len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_jpeg.abi.swEncode(
        &rgb_in,
        @intCast(k_jpg_w),
        @intCast(k_jpg_h),
        k_jpg_q,
        &jpeg_buf,
        jpeg_buf.len,
        &jpeg_len,
    ));
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_raster_encode(
        &jpeg_buf,
        jpeg_len,
        0,
        @intCast(rc.t.k_book_pixfmt_gray8),
        &ws,
        &jpg_gray8,
        jpg_gray8.len,
        &got,
    ));
    try testing.expectEqual(@as(u16, @intCast(k_jpg_w)), got.width);
    try testing.expectEqual(@as(u16, @intCast(k_jpg_h)), got.height);
    try testing.expectEqual(k_jpg_px, got.encoded_size);
    const want_mid: i32 = @intCast(((77 * (8 * 16)) + (150 * (8 * 16)) + (29 * (16 * 8))) >> 8);
    const got_mid: i32 = @intCast(jpg_gray8[(8 * k_jpg_w) + 8]);
    const diff: i32 = got_mid - want_mid;
    try testing.expect(@abs(diff) <= k_luma_err);
    try testing.expectEqual(@as(u32, 0), stb.live);
    try testing.expectEqual(@as(u32, 0), stb.offset);

    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_raster_encode(
        &jpeg_buf,
        jpeg_len,
        k_jpg_clamp,
        @intCast(rc.t.k_book_pixfmt_gray4),
        &ws,
        &jpg_gray8,
        jpg_gray8.len,
        &got,
    ));
    try testing.expectEqual(k_jpg_clamp, got.width);
    try testing.expectEqual(k_jpg_clamp, got.height);
    try testing.expectEqual(k_gray4_8x8, got.encoded_size);
    try testing.expectEqual(@as(u32, 0), stb.live);
    try testing.expectEqual(@as(u32, 0), stb.offset);
}
