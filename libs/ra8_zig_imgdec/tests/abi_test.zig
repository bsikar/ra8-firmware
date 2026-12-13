//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");
const abi = @import("ra8_zig_imgdec_abi");
const fixtures = @import("fixtures.zig");

extern fn ra8_zig_imgdec_bind(out: ?*abi.Handle, scratch: ?*abi.Scratch) callconv(.c) u16;

test "ra8_zig_imgdec_bind caps, sniffed PNG/JPEG decode, high-water, and error mapping" {
    var backing: [128 * 1024]u8 align(16) = undefined;
    var c_scratch = abi.Scratch{
        .base = &backing,
        .cap = backing.len,
    };
    var handle: abi.Handle = .{};

    // Null / invalid bind checks
    try std.testing.expectEqual(abi.Err.null_ptr, ra8_zig_imgdec_bind(null, &c_scratch));
    try std.testing.expectEqual(abi.Err.null_ptr, ra8_zig_imgdec_bind(&handle, null));
    var empty_scratch: abi.Scratch = .{};
    try std.testing.expectEqual(abi.Err.invalid_arg, ra8_zig_imgdec_bind(&handle, &empty_scratch));

    // Valid bind
    try std.testing.expectEqual(abi.Err.ok, ra8_zig_imgdec_bind(&handle, &c_scratch));
    try std.testing.expect(handle.iface != null);
    try std.testing.expect(handle.ctx != null);

    const iface = handle.iface.?;
    var caps: abi.Caps = .{};
    try std.testing.expectEqual(abi.Err.ok, iface.get_caps.?(handle.ctx, &caps));
    try std.testing.expectEqual(imgdec.FormatMask.supported, caps.formats);
    try std.testing.expectEqual(imgdec.PixelMask.supported, caps.pixels);
    try std.testing.expectEqual(imgdec.Limits.dim_max, caps.dim_max);
    try std.testing.expect(caps.streams);

    // Decode Pillow RGBA PNG via C ABI with sniff (format = 0)
    var dst_png: [19 * 13 * 4]u8 = undefined;
    const req_png = abi.Req{
        .bytes = &fixtures.png_pillow_rgba,
        .byte_count = fixtures.png_pillow_rgba.len,
        .dst = &dst_png,
        .dst_bytes = dst_png.len,
        .dst_stride = 0,
        .format = imgdec.FormatMask.none,
        .want = imgdec.PixelMask.rgba8888,
    };
    var out_png: abi.Image = .{};
    try std.testing.expectEqual(abi.Err.ok, iface.decode.?(handle.ctx, &req_png, &out_png));
    try std.testing.expectEqual(@as(u32, 19), out_png.width_px);
    try std.testing.expectEqual(@as(u32, 13), out_png.height_px);
    try std.testing.expectEqual(imgdec.FormatMask.png, out_png.format);
    try std.testing.expect(out_png.had_alpha);
    try std.testing.expectEqualSlices(u8, &fixtures.png_pillow_rgba_ref, &dst_png);
    try std.testing.expect(c_scratch.high_water > 0);
    try std.testing.expectEqual(@as(usize, 0), c_scratch.offset);

    // Decode Progressive JPEG via C ABI into Grey8
    var dst_jpg: [19 * 13]u8 = undefined;
    const req_jpg = abi.Req{
        .bytes = &fixtures.jpg_prog_gray,
        .byte_count = fixtures.jpg_prog_gray.len,
        .dst = &dst_jpg,
        .dst_bytes = dst_jpg.len,
        .dst_stride = 0,
        .format = imgdec.FormatMask.jpeg,
        .want = imgdec.PixelMask.grey8,
    };
    var out_jpg: abi.Image = .{};
    try std.testing.expectEqual(abi.Err.ok, iface.decode.?(handle.ctx, &req_jpg, &out_jpg));
    try std.testing.expectEqual(@as(u32, 19), out_jpg.width_px);
    try std.testing.expectEqual(@as(u32, 13), out_jpg.height_px);
    try std.testing.expectEqual(imgdec.FormatMask.jpeg, out_jpg.format);
    try std.testing.expect(!out_jpg.had_alpha);

    // Error mapping: destination too small -> invalid_size
    const req_small = abi.Req{
        .bytes = &fixtures.png_pillow_rgba,
        .byte_count = fixtures.png_pillow_rgba.len,
        .dst = &dst_png,
        .dst_bytes = 8,
        .format = imgdec.FormatMask.png,
        .want = imgdec.PixelMask.rgba8888,
    };
    try std.testing.expectEqual(abi.Err.invalid_size, iface.decode.?(handle.ctx, &req_small, &out_png));

    // Unsupported pixel layout -> not_supported
    const req_bad_px = abi.Req{
        .bytes = &fixtures.png_pillow_rgba,
        .byte_count = fixtures.png_pillow_rgba.len,
        .dst = &dst_png,
        .dst_bytes = dst_png.len,
        .format = imgdec.FormatMask.png,
        .want = 0x80,
    };
    try std.testing.expectEqual(abi.Err.not_supported, iface.decode.?(handle.ctx, &req_bad_px, &out_png));
}
