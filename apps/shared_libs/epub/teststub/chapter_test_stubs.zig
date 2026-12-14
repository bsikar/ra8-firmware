//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig stand-ins for the externs `src/epub_chapter_abi.zig` links: miniz's
//! reader trio, zip-guard entry hook, stb_truetype family, and sfnt guard.

const std = @import("std");

const ra8_err_t = u16;

const mz_zip_archive_file_stat = extern struct {
    m_file_index: u32,
    m_central_dir_ofs: u64,
    m_version_made_by: u16,
    m_version_needed: u16,
    m_bit_flag: u16,
    m_method: u16,
    m_crc32: u32,
    m_comp_size: u64,
    m_uncomp_size: u64,
};

export var teststub_locate_miss_prefixed: c_int = 0;
export var teststub_fail_stat: c_int = 0;
export var teststub_fail_extract: c_int = 0;
export var teststub_guard_result: c_int = 0;
export var teststub_entry_uncomp: u64 = 16;
export var teststub_font_offset: c_int = 0;
export var teststub_fail_sfnt_dir: c_int = 0;
export var teststub_fail_font_init: c_int = 0;
export var teststub_box_x0: c_int = 0;
export var teststub_box_y0: c_int = 0;
export var teststub_box_x1: c_int = 8;
export var teststub_box_y1: c_int = 16;

var capture_located_prefixed: [256]u8 = @splat(0);
var capture_located_bare: [256]u8 = @splat(0);
var capture_extract_buf: [512]u8 = @splat(0);
var capture_extract_len: usize = 0;
var capture_locate_calls: c_int = 0;
var capture_scale: f32 = 0.0;
var capture_make_stride: c_int = 0;
var capture_make_codepoint: c_int = 0;

export fn teststub_reset() callconv(.c) void {
    capture_located_prefixed[0] = 0;
    capture_located_bare[0] = 0;
    capture_extract_buf[0] = 0;
    capture_extract_len = 0;
    capture_locate_calls = 0;
    capture_scale = 0.0;
    capture_make_stride = 0;
    capture_make_codepoint = 0;
}

export fn teststub_located_prefixed() callconv(.c) [*:0]const u8 {
    return @ptrCast(&capture_located_prefixed);
}

export fn teststub_located_bare() callconv(.c) [*:0]const u8 {
    return @ptrCast(&capture_located_bare);
}

export fn teststub_extract_buf() callconv(.c) [*]const u8 {
    return &capture_extract_buf;
}

export fn teststub_extract_len() callconv(.c) usize {
    return capture_extract_len;
}

export fn teststub_locate_calls() callconv(.c) c_int {
    return capture_locate_calls;
}

export fn teststub_scale() callconv(.c) f32 {
    return capture_scale;
}

export fn teststub_make_stride() callconv(.c) c_int {
    return capture_make_stride;
}

export fn teststub_make_codepoint() callconv(.c) c_int {
    return capture_make_codepoint;
}

export fn mz_zip_reader_locate_file(zip: ?*anyopaque, name: ?[*:0]const u8, comment: ?[*:0]const u8, flags: c_uint) callconv(.c) c_int {
    _ = zip;
    _ = comment;
    _ = flags;
    capture_locate_calls += 1;
    const slot: *[256]u8 = if (capture_locate_calls == 1) &capture_located_prefixed else &capture_located_bare;
    const n = name orelse return -1;
    var i: usize = 0;
    while (i < slot.len - 1 and n[i] != 0) : (i += 1) {
        slot[i] = n[i];
    }
    slot[i] = 0;
    if (capture_locate_calls == 1 and teststub_locate_miss_prefixed != 0) {
        return -1;
    }
    if (n[0] == 0) return -1;
    return if (capture_locate_calls == 1) 2 else 3;
}

export fn mz_zip_reader_file_stat(zip: ?*anyopaque, index: c_uint, stat: ?*mz_zip_archive_file_stat) callconv(.c) c_int {
    _ = zip;
    if (teststub_fail_stat != 0) return 0;
    const s = stat.?;
    s.* = std.mem.zeroes(mz_zip_archive_file_stat);
    s.m_file_index = index;
    s.m_uncomp_size = teststub_entry_uncomp;
    return 1;
}

export fn priv_epub_zip_guard_entry(stat: ?*const mz_zip_archive_file_stat) callconv(.c) ra8_err_t {
    _ = stat;
    return @intCast(teststub_guard_result);
}

export fn mz_zip_reader_extract_to_mem(zip: ?*anyopaque, index: c_uint, buf: ?*anyopaque, len: usize, flags: c_uint) callconv(.c) c_int {
    _ = zip;
    _ = index;
    _ = flags;
    if (teststub_fail_extract != 0) return 0;
    capture_extract_len = @min(@as(usize, @intCast(teststub_entry_uncomp)), len);
    const dst: [*]u8 = @ptrCast(buf.?);
    @memset(dst[0..capture_extract_len], 0xAB);
    const cap_n = @min(capture_extract_len, capture_extract_buf.len);
    @memcpy(capture_extract_buf[0..cap_n], dst[0..cap_n]);
    return 1;
}

export fn stbtt_GetFontOffsetForIndex(data: ?[*]const u8, index: c_int) callconv(.c) c_int {
    _ = data;
    _ = index;
    return teststub_font_offset;
}

export fn stbtt_InitFont(info: ?*anyopaque, data: ?[*]const u8, data_size: c_int, offset: c_int) callconv(.c) c_int {
    _ = info;
    _ = data;
    _ = data_size;
    _ = offset;
    return if (teststub_fail_font_init != 0) 0 else 1;
}

export fn ra8_stbtt_sfnt_dir_in_bounds(data: ?[*]const u8, len: usize, fontstart: c_uint) callconv(.c) c_int {
    _ = data;
    _ = len;
    _ = fontstart;
    return if (teststub_fail_sfnt_dir != 0) 0 else 1;
}

export fn stbtt_ScaleForPixelHeight(info: ?*const anyopaque, height: f32) callconv(.c) f32 {
    _ = info;
    capture_scale = height;
    return height / 32.0;
}

export fn stbtt_GetCodepointBitmapBox(
    info: ?*const anyopaque,
    codepoint: c_int,
    xs: f32,
    ys: f32,
    ix0: ?*c_int,
    iy0: ?*c_int,
    ix1: ?*c_int,
    iy1: ?*c_int,
) callconv(.c) void {
    _ = info;
    _ = codepoint;
    _ = xs;
    _ = ys;
    ix0.?.* = teststub_box_x0;
    iy0.?.* = teststub_box_y0;
    ix1.?.* = teststub_box_x1;
    iy1.?.* = teststub_box_y1;
}

export fn stbtt_MakeCodepointBitmap(
    info: ?*const anyopaque,
    output: ?[*]u8,
    w: c_int,
    h: c_int,
    stride: c_int,
    xs: f32,
    ys: f32,
    codepoint: c_int,
) callconv(.c) void {
    _ = info;
    _ = xs;
    _ = ys;
    capture_make_stride = stride;
    capture_make_codepoint = codepoint;
    if (output != null and w > 0 and h > 0) {
        const bytes: usize = @intCast(@as(isize, w) * @as(isize, h));
        @memset(output.?[0..bytes], 0x77);
    }
}
