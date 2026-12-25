//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RGB565 <-> 8-bit RGB conversion and the shared binary-PPM (P6) writer.

const std = @import("std");
const abi = @import("viewer_api");

pub const panic = std.debug.no_panic;

const k_rgb565_r_shift: u4 = 11;
const k_rgb565_g_shift: u4 = 5;
const k_rgb565_r5_drop: u3 = 3;
const k_rgb565_g6_drop: u3 = 2;
const k_rgb565_r5_fill: u3 = 2;
const k_rgb565_g6_fill: u3 = 4;

const k_rgb565_r5_mask: u32 = 0x1F;
const k_rgb565_g6_mask: u32 = 0x3F;
const k_rgb565_b5_mask: u32 = 0x1F;

const k_ppm_channels: usize = 3;
const k_ppm_idx_r: usize = 0;
const k_ppm_idx_g: usize = 1;
const k_ppm_idx_b: usize = 2;

const k_ppm_header_bytes: usize = 32;
const k_ppm_chunk_pixels: usize = 1024;
const k_ppm_chunk_bytes: usize = k_ppm_chunk_pixels * k_ppm_channels;
const k_ppm_file_mode: std.c.mode_t = 0o666;

fn internalUnpack565(px: u16, rgb: *[k_ppm_channels]u8) void {
    const r5: u32 = (@as(u32, px) >> k_rgb565_r_shift) & k_rgb565_r5_mask;
    const g6: u32 = (@as(u32, px) >> k_rgb565_g_shift) & k_rgb565_g6_mask;
    const b5: u32 = @as(u32, px) & k_rgb565_b5_mask;

    rgb[k_ppm_idx_r] = @intCast((r5 << k_rgb565_r5_drop) | (r5 >> k_rgb565_r5_fill));
    rgb[k_ppm_idx_g] = @intCast((g6 << k_rgb565_g6_drop) | (g6 >> k_rgb565_g6_fill));
    rgb[k_ppm_idx_b] = @intCast((b5 << k_rgb565_r5_drop) | (b5 >> k_rgb565_r5_fill));
}

fn internalWriteAll(fd: c_int, bytes: []const u8) bool {
    var offset: usize = 0;
    while (offset < bytes.len) {
        const written = std.c.write(fd, bytes.ptr + offset, bytes.len - offset);
        if (written < 0 and std.c.errno(written) == .INTR) continue;
        if (written <= 0) return false;
        offset += @intCast(written);
    }
    return true;
}

pub fn ra8_viewer_write_ppm565(
    px_ptr: ?[*]const u16,
    w: u32,
    h: u32,
    path_ptr: ?[*:0]const u8,
) callconv(.c) abi.ra8_err_t {
    const px = px_ptr orelse return abi.k_ra8_err_null_ptr;
    const path = path_ptr orelse return abi.k_ra8_err_null_ptr;
    if (w == 0 or h == 0) return abi.k_ra8_err_invalid_size;
    if (@as(usize, w) > (std.math.maxInt(usize) / @as(usize, h))) return abi.k_ra8_err_invalid_size;

    var header_buf: [k_ppm_header_bytes]u8 = undefined;
    const header = std.fmt.bufPrint(&header_buf, "P6\n{d} {d}\n255\n", .{ w, h }) catch {
        return abi.k_ra8_err_invalid_size;
    };

    const flags: std.c.O = .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true };
    const fd = std.c.open(path, flags, k_ppm_file_mode);
    if (fd < 0) return abi.k_ra8_err_not_found;

    var ok = internalWriteAll(fd, header);
    const pixels: usize = @as(usize, w) * @as(usize, h);
    var chunk: [k_ppm_chunk_bytes]u8 = undefined;
    var consumed: usize = 0;
    while (ok and consumed < pixels) {
        const batch = @min(pixels - consumed, k_ppm_chunk_pixels);
        for (0..batch) |i| {
            const slot: *[k_ppm_channels]u8 = @ptrCast(&chunk[i * k_ppm_channels]);
            internalUnpack565(px[consumed + i], slot);
        }
        ok = internalWriteAll(fd, chunk[0 .. batch * k_ppm_channels]);
        consumed += batch;
    }
    const closed = std.c.close(fd);
    return if (ok and closed == 0) abi.k_ra8_ok else abi.k_ra8_err_not_found;
}

pub fn ra8_viewer_dump_ppm(
    r_ptr: ?*const abi.ra8_viewer_reader_t,
    path: ?[*:0]const u8,
) callconv(.c) abi.ra8_err_t {
    const r = r_ptr orelse return abi.k_ra8_err_null_ptr;
    if (path == null) return abi.k_ra8_err_null_ptr;
    return ra8_viewer_write_ppm565(r.fb, abi.k_ra8_viewer_fb_width, abi.k_ra8_viewer_fb_height, path);
}

test "rabook_viewer ppm unpack565 expands 5/6/5 channels to full 8-bit range" {
    const testing = std.testing;
    var rgb: [3]u8 = @splat(0);
    internalUnpack565(0x0000, &rgb);
    try testing.expectEqual([3]u8{ 0, 0, 0 }, rgb);
    internalUnpack565(0xFFFF, &rgb);
    try testing.expectEqual([3]u8{ 255, 255, 255 }, rgb);
    internalUnpack565(0xF800, &rgb);
    try testing.expectEqual([3]u8{ 255, 0, 0 }, rgb);
    internalUnpack565(0x07E0, &rgb);
    try testing.expectEqual([3]u8{ 0, 255, 0 }, rgb);
    internalUnpack565(0x001F, &rgb);
    try testing.expectEqual([3]u8{ 0, 0, 255 }, rgb);
}
