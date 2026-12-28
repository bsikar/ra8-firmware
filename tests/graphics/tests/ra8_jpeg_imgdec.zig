// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_jpeg_imgdec`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_imgdec = @import("fw_imgdec");
const fw_jpeg = @import("fw_jpeg");
const fw_err = fw_core.err;
const jpeg_quality_high: u8 = 90;

fn imgdecGetCaps(dec: ?*const fw_imgdec.Handle, out: ?*fw_imgdec.Caps) fw_err.Err {
    const slot = out orelse return fw_err.null_ptr;
    const handle = dec orelse return fw_err.null_ptr;
    return fw_imgdec.fabric.fetchCaps(handle, slot);
}

fn imgdecSupports(dec: ?*const fw_imgdec.Handle, format: u32, pixel: u32, out_ok: ?*bool) fw_err.Err {
    const slot = out_ok orelse return fw_err.null_ptr;
    const handle = dec orelse {
        slot.* = false;
        return fw_err.null_ptr;
    };
    return fw_imgdec.fabric.supports(handle, format, pixel, slot);
}

fn imgdecDecode(dec: ?*const fw_imgdec.Handle, req: ?*const fw_imgdec.Req, out: ?*fw_imgdec.Image) fw_err.Err {
    const slot = out orelse return fw_err.null_ptr;
    const handle = dec orelse return fw_err.null_ptr;
    const request = req orelse {
        slot.* = .{};
        return fw_err.null_ptr;
    };
    return fw_imgdec.fabric.decode(handle, request, slot, fw_imgdec.arena_ops);
}

const t_w: u32 = 16;
const t_h: u32 = 16;
const t_bpp: u32 = 3;
const t_stride: u32 = t_w * t_bpp;
const t_rgb_bytes: u32 = t_w * t_h * t_bpp;
const t_jpeg_cap: usize = 4096;
const t_mse_max: u32 = 65;
const t_pad_stride: u32 = (t_w * t_bpp) + 4;
const t_short_stride: u32 = 8;
const t_byte_mask: u32 = 0xFF;

var jpeg: [t_jpeg_cap]u8 = @splat(0);
var jpeg_len: u32 = 0;
var rgb_in: [t_rgb_bytes]u8 = @splat(0);
var rgb_out: [t_rgb_bytes]u8 = @splat(0);
var fixture_ready: bool = false;

fn fillGradient(rgb: []u8, w: u32, h: u32) void {
    for (0..h) |y| {
        for (0..w) |x| {
            const i = ((y * w) + x) * t_bpp;
            rgb[i + 0] = @intCast((x * 16) & t_byte_mask);
            rgb[i + 1] = @intCast((y * 16) & t_byte_mask);
            rgb[i + 2] = @intCast(((x + y) * 8) & t_byte_mask);
        }
    }
}

fn ensureFixture() !void {
    if (fixture_ready) return;
    fillGradient(&rgb_in, t_w, t_h);
    const enc = fw_jpeg.encodeCode(
        &rgb_in,
        @intCast(t_w),
        @intCast(t_h),
        @intCast(jpeg_quality_high),
        &jpeg,
        @intCast(t_jpeg_cap),
        &jpeg_len,
    );
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), enc);
    fixture_ready = true;
}

fn mseHelper(a: []const u8, b: []const u8, n: u32) u32 {
    var acc: u64 = 0;
    for (0..n) |i| {
        const d: i32 = @as(i32, a[i]) - @as(i32, b[i]);
        acc += @as(u64, @intCast(d * d));
    }
    return @intCast(acc / @as(u64, n));
}

fn reqHelper(dst_bytes: u32, dst_stride: u32, want: u32) fw_imgdec.Req {
    return .{
        .bytes = &jpeg,
        .byte_count = jpeg_len,
        .arena = null,
        .dst = &rgb_out,
        .dst_bytes = dst_bytes,
        .dst_stride = dst_stride,
        .format = fw_imgdec.Format.none,
        .want = want,
    };
}

test "jpeg backend advertises baseline JPEG into packed RGB888 only" {
    try ensureFixture();
    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));

    var caps: fw_imgdec.Caps = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), imgdecGetCaps(&dec, &caps));
    try std.testing.expectEqual(@as(u32, fw_imgdec.Format.jpeg), caps.formats);
    try std.testing.expectEqual(@as(u32, fw_imgdec.Pixel.rgb888), caps.pixels);
    try std.testing.expectEqual(@as(u32, 0), caps.scratch_bytes);
    try std.testing.expectEqual(@as(u32, 0), caps.scratch_align);
    try std.testing.expectEqual(@as(u32, fw_imgdec.Limits.dim_max), caps.dim_max);
    try std.testing.expect(!caps.streams);
}

test "jpeg backend opens exactly one format/layout pair" {
    try ensureFixture();
    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));

    var ok: bool = false;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), imgdecSupports(&dec, fw_imgdec.Format.jpeg, fw_imgdec.Pixel.rgb888, &ok));
    try std.testing.expect(ok);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), imgdecSupports(&dec, fw_imgdec.Format.jpeg, fw_imgdec.Pixel.rgba8888, &ok));
    try std.testing.expect(!ok);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), imgdecSupports(&dec, fw_imgdec.Format.png, fw_imgdec.Pixel.rgb888, &ok));
    try std.testing.expect(!ok);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), imgdecSupports(&dec, fw_imgdec.Format.webp, fw_imgdec.Pixel.rgb888, &ok));
    try std.testing.expect(!ok);
}

test "a sniffed JPEG decodes and the result describes what was written" {
    try ensureFixture();
    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));

    rgb_out = @splat(0);
    const req = reqHelper(t_rgb_bytes, 0, fw_imgdec.Pixel.rgb888);
    var img: fw_imgdec.Image = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), imgdecDecode(&dec, &req, &img));

    try std.testing.expectEqual(t_w, img.width_px);
    try std.testing.expectEqual(t_h, img.height_px);
    try std.testing.expectEqual(t_stride, img.stride);
    try std.testing.expectEqual(t_rgb_bytes, img.used_bytes);
    try std.testing.expectEqual(@as(u32, fw_imgdec.Format.jpeg), @as(u32, img.format));
    try std.testing.expectEqual(@as(u32, fw_imgdec.Pixel.rgb888), @as(u32, img.pixel));
    try std.testing.expect(!img.had_alpha);

    const mse = mseHelper(&rgb_in, &rgb_out, t_rgb_bytes);
    try std.testing.expect(mse < t_mse_max);
}

test "declaring JPEG reaches the same surface as sniffing it" {
    try ensureFixture();
    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));

    rgb_out = @splat(0);
    var req = reqHelper(t_rgb_bytes, 0, fw_imgdec.Pixel.rgb888);
    req.format = fw_imgdec.Format.jpeg;
    var img: fw_imgdec.Image = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), imgdecDecode(&dec, &req, &img));
    try std.testing.expectEqual(t_w, img.width_px);
    try std.testing.expectEqual(t_rgb_bytes, img.used_bytes);
}

// MC/DC: `(dst_stride != 0) && (dst_stride > stride)` in `libs/codecs/fw_jpeg/src/jpeg_imgdec.zig`.
test "a padded destination stride is refused, not silently ignored" {
    try ensureFixture();
    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));
    var img: fw_imgdec.Image = .{};

    const packed_req = reqHelper(t_rgb_bytes, 0, fw_imgdec.Pixel.rgb888);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), imgdecDecode(&dec, &packed_req, &img));

    const padded = reqHelper(t_rgb_bytes, t_pad_stride, fw_imgdec.Pixel.rgb888);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), imgdecDecode(&dec, &padded, &img));
    try std.testing.expectEqual(@as(u32, 0), img.width_px);

    const narrow = reqHelper(t_rgb_bytes, t_short_stride, fw_imgdec.Pixel.rgb888);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), imgdecDecode(&dec, &narrow, &img));
    try std.testing.expectEqual(@as(u32, 0), img.used_bytes);
}

test "a destination one byte short of the surface is refused" {
    try ensureFixture();
    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));

    const req = reqHelper(t_rgb_bytes - 1, 0, fw_imgdec.Pixel.rgb888);
    var img: fw_imgdec.Image = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), imgdecDecode(&dec, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), img.used_bytes);
}

test "an RGBA destination is refused before the codec runs" {
    try ensureFixture();
    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));

    rgb_out = @splat(0);
    const req = reqHelper(t_rgb_bytes, 0, fw_imgdec.Pixel.rgba8888);
    var img: fw_imgdec.Image = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), imgdecDecode(&dec, &req, &img));
    try std.testing.expectEqual(@as(u8, 0), rgb_out[0]);
}

test "a PNG declared as JPEG is refused by the codec, not accepted" {
    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));

    const png = [_]u8{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D };
    const req = fw_imgdec.Req{
        .bytes = &png,
        .byte_count = png.len,
        .arena = null,
        .dst = &rgb_out,
        .dst_bytes = t_rgb_bytes,
        .dst_stride = 0,
        .format = fw_imgdec.Format.jpeg,
        .want = fw_imgdec.Pixel.rgb888,
    };
    var img: fw_imgdec.Image = .{};
    try std.testing.expect(imgdecDecode(&dec, &req, &img) != fw_err.ok);
    try std.testing.expectEqual(@as(u32, 0), img.width_px);
}

test "bind refuses a null handle and binds a stateless one" {
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), fw_jpeg.bindImgdec(null));

    var dec: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&dec));
    try std.testing.expect(dec.iface != null);
    try std.testing.expect(dec.ctx == null);

    var again: fw_imgdec.Handle = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.bindImgdec(&again));
    try std.testing.expect(again.iface == dec.iface);
}
