// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec.c`.

const std = @import("std");
const c = @import("c");

const Spy = struct {
    caps: c.ra8_imgdec_caps_t = std.mem.zeroes(c.ra8_imgdec_caps_t),
    caps_result: c.ra8_err_t = c.k_ra8_ok,
    decode_result: c.ra8_err_t = c.k_ra8_ok,
    caps_calls: u32 = 0,
    decode_calls: u32 = 0,
    last_req: c.ra8_imgdec_req_t = std.mem.zeroes(c.ra8_imgdec_req_t),
};

fn internalSpyCaps(ctx: ?*anyopaque, out: [*c]c.ra8_imgdec_caps_t) callconv(.c) c.ra8_err_t {
    const spy: *Spy = @ptrCast(@alignCast(ctx.?));
    spy.caps_calls += 1;
    if (spy.caps_result != c.k_ra8_ok) {
        return spy.caps_result;
    }
    out.* = spy.caps;
    return c.k_ra8_ok;
}

fn internalSpyDecode(
    ctx: ?*anyopaque,
    req: [*c]const c.ra8_imgdec_req_t,
    out: [*c]c.ra8_imgdec_image_t,
) callconv(.c) c.ra8_err_t {
    const spy: *Spy = @ptrCast(@alignCast(ctx.?));
    spy.decode_calls += 1;
    spy.last_req = req.*;
    if (spy.decode_result != c.k_ra8_ok) {
        return spy.decode_result;
    }
    out.*.width_px = 4;
    out.*.height_px = 2;
    out.*.stride = 4 * c.ra8_imgdec_pixel_bytes(req.*.want);
    out.*.used_bytes = out.*.stride * 2;
    out.*.format = c.k_ra8_imgdec_format_png;
    out.*.pixel = req.*.want;
    out.*.had_alpha = false;
    return c.k_ra8_ok;
}

const k_spy_iface: c.ra8_imgdec_iface_t = .{
    .get_caps = internalSpyCaps,
    .decode = internalSpyDecode,
};

fn internalSpyReset(spy: *Spy) void {
    spy.* = .{};
    spy.caps.formats = @as(u32, @intCast(c.k_ra8_imgdec_format_png)) | @as(u32, @intCast(c.k_ra8_imgdec_format_webp));
    spy.caps.pixels = @as(u32, @intCast(c.k_ra8_imgdec_pixel_rgba8888)) | @as(u32, @intCast(c.k_ra8_imgdec_pixel_grey8));
    spy.caps.scratch_bytes = 0;
    spy.caps.scratch_align = 4;
    spy.caps.dim_max = 4096;
    spy.caps.streams = false;
}

var s_encoded: [16]u8 = .{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0, 0, 0, 0, 0 };
var s_surface: [256]u8 = @splat(0);
var s_arena_backing: [512]u8 = @splat(0);

fn internalMakeReq(arena: [*c]c.ra8_arena_t) c.ra8_imgdec_req_t {
    return .{
        .bytes = &s_encoded,
        .byte_count = @intCast(s_encoded.len),
        .arena = arena,
        .dst = &s_surface,
        .dst_bytes = @intCast(s_surface.len),
        .dst_stride = 0,
        .format = c.k_ra8_imgdec_format_png,
        .want = c.k_ra8_imgdec_pixel_rgba8888,
    };
}

test "pixel bytes per layout" {
    try std.testing.expectEqual(@as(u32, 1), c.ra8_imgdec_pixel_bytes(c.k_ra8_imgdec_pixel_grey8));
    try std.testing.expectEqual(@as(u32, 3), c.ra8_imgdec_pixel_bytes(c.k_ra8_imgdec_pixel_rgb888));
    try std.testing.expectEqual(@as(u32, 4), c.ra8_imgdec_pixel_bytes(c.k_ra8_imgdec_pixel_rgba8888));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_imgdec_pixel_bytes(c.k_ra8_imgdec_pixel_none));
    const two_layouts: c.ra8_imgdec_pixel_t = @intCast(
        @as(u32, @intCast(c.k_ra8_imgdec_pixel_grey8)) | @as(u32, @intCast(c.k_ra8_imgdec_pixel_rgb888)),
    );
    try std.testing.expectEqual(@as(u32, 0), c.ra8_imgdec_pixel_bytes(two_layouts));
}

test "an unbound handle decodes nothing" {
    var dec = std.mem.zeroes(c.ra8_imgdec_t);
    var caps = std.mem.zeroes(c.ra8_imgdec_caps_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_imgdec_get_caps(&dec, &caps));
    try std.testing.expectEqual(@as(u32, 0), caps.formats);

    var ok: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    const req = internalMakeReq(null);
    var out = std.mem.zeroes(c.ra8_imgdec_image_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_imgdec_decode(&dec, &req, &out));
}

test "null arguments are refused" {
    var spy: Spy = .{};
    internalSpyReset(&spy);
    var dec: c.ra8_imgdec_t = .{
        .iface = &k_spy_iface,
        .ctx = &spy,
    };

    var caps = std.mem.zeroes(c.ra8_imgdec_caps_t);
    var out = std.mem.zeroes(c.ra8_imgdec_image_t);
    var req = internalMakeReq(null);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_get_caps(null, &caps));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_get_caps(&dec, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_decode(null, &req, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_decode(&dec, null, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_decode(&dec, &req, null));

    req.bytes = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_decode(&dec, &req, &out));
    req = internalMakeReq(null);
    req.dst = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_decode(&dec, &req, &out));

    try std.testing.expectEqual(@as(u32, 0), spy.decode_calls);
}

test "a malformed request never reaches the backend" {
    var spy: Spy = .{};
    internalSpyReset(&spy);
    var dec: c.ra8_imgdec_t = .{
        .iface = &k_spy_iface,
        .ctx = &spy,
    };
    var out = std.mem.zeroes(c.ra8_imgdec_image_t);

    var req = internalMakeReq(null);
    req.byte_count = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_decode(&dec, &req, &out));

    req = internalMakeReq(null);
    req.dst_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_decode(&dec, &req, &out));

    req = internalMakeReq(null);
    req.dst_stride = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_decode(&dec, &req, &out));

    req = internalMakeReq(null);
    req.dst_bytes = 2;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_decode(&dec, &req, &out));

    req = internalMakeReq(null);
    req.want = c.k_ra8_imgdec_pixel_none;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_imgdec_decode(&dec, &req, &out));

    req = internalMakeReq(null);
    req.format = @intCast(
        @as(u32, @intCast(c.k_ra8_imgdec_format_png)) | @as(u32, @intCast(c.k_ra8_imgdec_format_webp)),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_imgdec_decode(&dec, &req, &out));

    try std.testing.expectEqual(@as(u32, 0), spy.decode_calls);
}

test "an unadvertised format or layout is refused, not attempted" {
    var spy: Spy = .{};
    internalSpyReset(&spy);
    var dec: c.ra8_imgdec_t = .{
        .iface = &k_spy_iface,
        .ctx = &spy,
    };
    var out = std.mem.zeroes(c.ra8_imgdec_image_t);

    var req = internalMakeReq(null);
    req.format = c.k_ra8_imgdec_format_jpeg;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_decode(&dec, &req, &out));

    req = internalMakeReq(null);
    req.want = c.k_ra8_imgdec_pixel_rgb888;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_decode(&dec, &req, &out));

    try std.testing.expectEqual(@as(u32, 0), spy.decode_calls);
}

test "supports answers the pair, not one half of it" {
    var spy: Spy = .{};
    internalSpyReset(&spy);
    var dec: c.ra8_imgdec_t = .{
        .iface = &k_spy_iface,
        .ctx = &spy,
    };
    var ok: bool = false;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_webp, c.k_ra8_imgdec_pixel_grey8, &ok),
    );
    try std.testing.expect(ok);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_webp, c.k_ra8_imgdec_pixel_rgb888, &ok),
    );
    try std.testing.expect(!ok);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_gif, c.k_ra8_imgdec_pixel_grey8, &ok),
    );
    try std.testing.expect(!ok);

    ok = true;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_none, c.k_ra8_imgdec_pixel_grey8, &ok),
    );
    try std.testing.expect(!ok);
}

test "scratch is a published budget the fabric enforces" {
    var spy: Spy = .{};
    internalSpyReset(&spy);
    spy.caps.scratch_bytes = 256;
    var dec: c.ra8_imgdec_t = .{
        .iface = &k_spy_iface,
        .ctx = &spy,
    };
    var out = std.mem.zeroes(c.ra8_imgdec_image_t);

    var req = internalMakeReq(null);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 0), spy.decode_calls);

    var small = std.mem.zeroes(c.ra8_arena_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&small, &s_arena_backing, 64));
    req = internalMakeReq(&small);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 0), spy.decode_calls);

    var big = std.mem.zeroes(c.ra8_arena_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_arena_init(&big, &s_arena_backing, @intCast(s_arena_backing.len)),
    );
    req = internalMakeReq(&big);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 1), spy.decode_calls);
    try std.testing.expect(spy.last_req.arena == &big);
}

test "a backend that advertises nonsense is refused" {
    var spy: Spy = .{};
    internalSpyReset(&spy);
    var dec: c.ra8_imgdec_t = .{
        .iface = &k_spy_iface,
        .ctx = &spy,
    };
    var caps = std.mem.zeroes(c.ra8_imgdec_caps_t);
    var out = std.mem.zeroes(c.ra8_imgdec_image_t);

    spy.caps.formats = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_imgdec_get_caps(&dec, &caps));

    internalSpyReset(&spy);
    spy.caps.pixels = 0x80;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_imgdec_get_caps(&dec, &caps));

    internalSpyReset(&spy);
    spy.caps.dim_max = 99999;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_imgdec_get_caps(&dec, &caps));

    internalSpyReset(&spy);
    spy.caps_result = c.k_ra8_err_busy;
    const req = internalMakeReq(null);
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 0), spy.decode_calls);

    internalSpyReset(&spy);
    const k_half: c.ra8_imgdec_iface_t = .{
        .get_caps = internalSpyCaps,
        .decode = null,
    };
    var half: c.ra8_imgdec_t = .{
        .iface = &k_half,
        .ctx = &spy,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_imgdec_decode(&half, &req, &out));
}

test "a good decode passes through, a failed one reports nothing" {
    var spy: Spy = .{};
    internalSpyReset(&spy);
    var dec: c.ra8_imgdec_t = .{
        .iface = &k_spy_iface,
        .ctx = &spy,
    };
    var out = std.mem.zeroes(c.ra8_imgdec_image_t);

    const req = internalMakeReq(null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 4), out.width_px);
    try std.testing.expectEqual(@as(u32, 2), out.height_px);
    try std.testing.expectEqual(@as(u32, 16), out.stride);
    try std.testing.expectEqual(@as(u32, 32), out.used_bytes);
    try std.testing.expectEqual(c.k_ra8_imgdec_pixel_rgba8888, out.pixel);
    try std.testing.expectEqual(@as(u32, 1), spy.decode_calls);

    internalSpyReset(&spy);
    var sniff = internalMakeReq(null);
    sniff.format = c.k_ra8_imgdec_format_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_decode(&dec, &sniff, &out));
    try std.testing.expectEqual(@as(u32, 1), spy.decode_calls);

    internalSpyReset(&spy);
    spy.decode_result = c.k_ra8_err_crc_mismatch;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 0), out.width_px);
    try std.testing.expectEqual(@as(u32, 0), out.used_bytes);
}
