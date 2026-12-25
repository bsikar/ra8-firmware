//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! A set of bound decoders answered as one: the caller names a format and a
//! destination layout, and the mux picks the member that advertises both.
//!
//! Like the fabric, these entries return a bare `ra8_err_t`, because a member's
//! own error code travels through them unchanged.

const abi = @import("types.zig");
const arena = @import("arena.zig");
const fabric = @import("fabric.zig");
const sniff_mod = @import("sniff.zig");
const vocab = @import("vocab.zig");

const Caps = abi.Caps;
const Err = vocab.Err;
const Format = vocab.Format;
const Geom = abi.Geom;
const Handle = abi.Handle;
const Image = abi.Image;
const Mux = abi.Mux;
const Pixel = vocab.Pixel;
const Req = abi.Req;
const scratch_mod = @import("scratch.zig");

/// The ring-below seam, re-exported for the same reason the fabric does it.
pub const Ops = arena.Ops;

fn usable(mux: *const Mux) u16 {
    if (mux.count == 0) return Err.not_initialized;
    if (mux.count > abi.mux_max) return Err.invalid_state;
    return Err.ok;
}

fn capsCover(caps: *const Caps, format: u32, pixel: u32) bool {
    return (format & caps.formats) != 0 and (pixel & caps.pixels) != 0;
}

/// The first member advertising both, or null with `Err.ok` when none does.
fn find(mux: *const Mux, format: u32, pixel: u32, out: *?*const Handle) u16 {
    out.* = null;

    for (mux.members[0..mux.count]) |*member| {
        var caps: Caps = .{};
        const err = fabric.fetchCaps(member, &caps);
        if (err != Err.ok) return err;
        if (capsCover(&caps, format, pixel)) {
            out.* = member;
            return Err.ok;
        }
    }
    return Err.ok;
}

fn pairOk(mux: *const Mux, format: u32, pixel: u32) u16 {
    if (!vocab.oneDefinedBit(format, Format.mask) or !vocab.oneDefinedBit(pixel, Pixel.mask)) {
        return Err.invalid_arg;
    }
    return usable(mux);
}

fn routeReqOk(req: *const Req) u16 {
    if (req.bytes == null or req.dst == null) return Err.null_ptr;
    if (req.byte_count == 0) return Err.invalid_size;
    if (!vocab.oneDefinedBit(req.want, Pixel.mask)) return Err.invalid_arg;
    if (req.format != Format.none and !vocab.oneDefinedBit(req.format, Format.mask)) {
        return Err.invalid_arg;
    }
    return Err.ok;
}

fn sniffFormat(bytes: []const u8, out: *u32) u16 {
    out.* = sniff_mod.sniff(bytes) catch return Err.not_supported;
    return Err.ok;
}

fn resolve(req: *const Req, out: *u32) u16 {
    if (req.format != Format.none) {
        out.* = req.format;
        return Err.ok;
    }
    const bytes_ptr = req.bytes orelse return Err.null_ptr;
    return sniffFormat(bytes_ptr[0..req.byte_count], out);
}

pub fn init(mux: *Mux) u16 {
    mux.* = .{};
    return Err.ok;
}

/// Take a copy of `dec`, once its capability record has proven readable.
pub fn add(mux: *Mux, dec: *const Handle) u16 {
    if (mux.count >= abi.mux_max) return Err.no_mem;

    var caps: Caps = .{};
    const err = fabric.fetchCaps(dec, &caps);
    if (err != Err.ok) return err;

    mux.members[mux.count] = dec.*;
    mux.count += 1;
    return Err.ok;
}

/// Every container the set opens into `pixel`.
pub fn formats(mux: *const Mux, pixel: u32, out_formats: *u32) u16 {
    out_formats.* = Format.none;
    if (!vocab.oneDefinedBit(pixel, Pixel.mask)) return Err.invalid_arg;

    const ready = usable(mux);
    if (ready != Err.ok) return ready;

    var openable: u32 = 0;
    for (mux.members[0..mux.count]) |*member| {
        var caps: Caps = .{};
        const err = fabric.fetchCaps(member, &caps);
        if (err != Err.ok) return err;
        if ((pixel & caps.pixels) != 0) openable |= caps.formats;
    }

    out_formats.* = openable;
    return Err.ok;
}

pub fn supports(mux: *const Mux, format: u32, pixel: u32, out_ok: *bool) u16 {
    out_ok.* = false;

    const ready = pairOk(mux, format, pixel);
    if (ready != Err.ok) return ready;

    var member: ?*const Handle = null;
    const err = find(mux, format, pixel, &member);
    if (err != Err.ok) return err;

    out_ok.* = member != null;
    return Err.ok;
}

pub fn route(mux: *const Mux, format: u32, pixel: u32, out: *?*const Handle) u16 {
    out.* = null;

    const ready = pairOk(mux, format, pixel);
    if (ready != Err.ok) return ready;

    var member: ?*const Handle = null;
    const err = find(mux, format, pixel, &member);
    if (err != Err.ok) return err;

    out.* = member orelse return Err.not_supported;
    return Err.ok;
}

pub fn decode(mux: *const Mux, req: *const Req, out: *Image, ops: arena.Ops) u16 {
    out.* = .{};

    const ready = usable(mux);
    if (ready != Err.ok) return ready;

    const req_err = routeReqOk(req);
    if (req_err != Err.ok) return req_err;

    var format: u32 = Format.none;
    const format_err = resolve(req, &format);
    if (format_err != Err.ok) return format_err;

    var member: ?*const Handle = null;
    const route_err = route(mux, format, req.want, &member);
    if (route_err != Err.ok) return route_err;

    const selected = member orelse return Err.not_supported;
    var resolved = req.*;
    resolved.format = format;
    return fabric.decode(selected, &resolved, out, ops);
}

/// The widest scratch demand in the set, and the strictest alignment.
pub fn scratchBudget(mux: *const Mux, out_bytes: *u32, out_align: *u32) u16 {
    out_bytes.* = 0;
    out_align.* = 0;

    const ready = usable(mux);
    if (ready != Err.ok) return ready;

    var bytes: u32 = 0;
    var alignment: u32 = 0;
    for (mux.members[0..mux.count]) |*member| {
        var caps: Caps = .{};
        const err = fabric.fetchCaps(member, &caps);
        if (err != Err.ok) return err;
        if (caps.scratch_bytes > bytes) bytes = caps.scratch_bytes;
        if (caps.scratch_align > alignment) alignment = caps.scratch_align;
    }

    out_bytes.* = bytes;
    out_align.* = if (alignment == 0) scratch_mod.Limits.alignment else alignment;
    return Err.ok;
}

pub fn probe(
    mux: *const Mux,
    bytes: []const u8,
    pixel: u32,
    out_geom: *Geom,
    out_member: ?*?*const Handle,
) u16 {
    out_geom.* = .{};
    if (out_member) |slot| slot.* = null;

    if (!vocab.oneDefinedBit(pixel, Pixel.mask)) return Err.invalid_arg;

    const ready = usable(mux);
    if (ready != Err.ok) return ready;
    if (bytes.len == 0) return Err.invalid_size;

    var format: u32 = Format.none;
    const format_err = sniffFormat(bytes, &format);
    if (format_err != Err.ok) return format_err;

    var member: ?*const Handle = null;
    const route_err = route(mux, format, pixel, &member);
    if (route_err != Err.ok) return route_err;

    const selected = member orelse return Err.not_supported;
    var geom: Geom = .{};
    const err = fabric.probe(selected, bytes, &geom);
    if (err != Err.ok) return err;

    out_geom.* = geom;
    if (out_member) |slot| slot.* = member;
    return Err.ok;
}

const Iface = abi.Iface;

const std = @import("std");
const test_sut = @This();

/// What a fake backend answers with, and what it recorded being asked.
const Backend = struct {
    caps: Caps = .{},
    caps_err: u16 = Err.ok,
    decode_err: u16 = Err.ok,
    produced: Image = .{},
    saw_format: u32 = Format.none,
    decode_calls: u32 = 0,

    fn getCaps(ctx: ?*anyopaque, out: *Caps) callconv(.c) u16 {
        const self: *Backend = @ptrCast(@alignCast(ctx.?));
        out.* = self.caps;
        return self.caps_err;
    }

    fn decode(ctx: ?*anyopaque, req: *const Req, out: *Image) callconv(.c) u16 {
        const self: *Backend = @ptrCast(@alignCast(ctx.?));
        self.decode_calls += 1;
        self.saw_format = req.format;
        out.* = self.produced;
        return self.decode_err;
    }
};

const full_iface = Iface{ .get_caps = Backend.getCaps, .decode = Backend.decode };

fn handleFor(backend: *Backend) Handle {
    return .{ .iface = &full_iface, .ctx = backend };
}

/// A backend that opens PNG into RGBA and needs no scratch.
fn plainBackend() Backend {
    return .{ .caps = .{
        .formats = Format.png,
        .pixels = Pixel.rgba8888,
        .dim_max = 4096,
    } };
}

const png_head = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };

fn pngOf(width: u32, height: u32) [24]u8 {
    var out: [24]u8 = @splat(0);
    @memcpy(out[0..8], &png_head);
    @memcpy(out[12..16], "IHDR");
    std.mem.writeInt(u32, out[16..20], width, .big);
    std.mem.writeInt(u32, out[20..24], height, .big);
    return out;
}

var arena_seen: u32 = 0;

fn remainingPlenty(arena_ptr: ?*anyopaque, out: *u32) u16 {
    _ = arena_ptr;
    arena_seen += 1;
    out.* = 1 << 20;
    return Err.ok;
}

fn remainingTiny(arena_ptr: ?*anyopaque, out: *u32) u16 {
    _ = arena_ptr;
    out.* = 8;
    return Err.ok;
}

fn remainingFails(arena_ptr: ?*anyopaque, out: *u32) u16 {
    _ = arena_ptr;
    out.* = 0;
    return 0x4343;
}

fn carveRefuses(a: ?*anyopaque, b: u32, c: u32, out: *?*anyopaque) u16 {
    _ = a;
    _ = b;
    _ = c;
    out.* = null;
    return Err.invalid_state;
}

var dummy_arena: u8 = 0;

const plenty = test_sut.Ops{ .remaining = remainingPlenty, .carve = carveRefuses };

fn backendOf(fmt_mask: u32, pixels: u32) Backend {
    return .{ .caps = .{ .formats = fmt_mask, .pixels = pixels, .dim_max = 4096 } };
}

test "an empty set is not initialised" {
    var set = Mux{};
    var ok = true;
    try std.testing.expectEqual(Err.not_initialized, test_sut.supports(@ptrCast(&set), Format.png, Pixel.rgba8888, &ok));
    try std.testing.expect(!ok);
}

test "init clears the set" {
    var set = Mux{ .count = 3 };
    try std.testing.expectEqual(Err.ok, test_sut.init(@ptrCast(&set)));
    try std.testing.expectEqual(@as(u32, 0), set.count);
}

test "add takes a copy once the capability record reads back" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    try std.testing.expectEqual(Err.ok, test_sut.add(@ptrCast(&set), @ptrCast(&dec)));
    try std.testing.expectEqual(@as(u32, 1), set.count);
}

test "add refuses a backend whose record is unusable" {
    var backend = backendOf(0, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.add(@ptrCast(&set), @ptrCast(&dec)));
    try std.testing.expectEqual(@as(u32, 0), set.count);
}

test "the set holds four members and refuses a fifth" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    for (0..4) |_| try std.testing.expectEqual(Err.ok, test_sut.add(@ptrCast(&set), @ptrCast(&dec)));
    try std.testing.expectEqual(Err.no_mem, test_sut.add(@ptrCast(&set), @ptrCast(&dec)));
}

test "formats unions every member that writes the layout asked for" {
    var png_rgba = backendOf(Format.png, Pixel.rgba8888);
    var gif_grey = backendOf(Format.gif, Pixel.grey8);
    var webp_rgba = backendOf(Format.webp, Pixel.rgba8888);
    const a = handleFor(&png_rgba);
    const b = handleFor(&gif_grey);
    const c = handleFor(&webp_rgba);

    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&a));
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&b));
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&c));

    var openable: u32 = 0;
    try std.testing.expectEqual(Err.ok, test_sut.formats(@ptrCast(&set), Pixel.rgba8888, &openable));
    try std.testing.expectEqual(Format.png | Format.webp, openable);

    try std.testing.expectEqual(Err.ok, test_sut.formats(@ptrCast(&set), Pixel.grey8, &openable));
    try std.testing.expectEqual(Format.gif, openable);
}

test "formats needs one defined pixel bit" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    var openable: u32 = 0;
    try std.testing.expectEqual(Err.invalid_arg, test_sut.formats(@ptrCast(&set), 0, &openable));
    try std.testing.expectEqual(Err.invalid_arg, test_sut.formats(@ptrCast(&set), Pixel.grey8 | Pixel.rgb888, &openable));
}

test "route picks the first member covering both sides" {
    var first = backendOf(Format.png, Pixel.rgba8888);
    var second = backendOf(Format.png | Format.gif, Pixel.rgba8888);
    const a = handleFor(&first);
    const b = handleFor(&second);

    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&a));
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&b));

    var member: ?*const Handle = null;
    try std.testing.expectEqual(Err.ok, test_sut.route(@ptrCast(&set), Format.png, Pixel.rgba8888, @ptrCast(&member)));
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&first)), member.?.ctx);

    try std.testing.expectEqual(Err.ok, test_sut.route(@ptrCast(&set), Format.gif, Pixel.rgba8888, @ptrCast(&member)));
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&second)), member.?.ctx);
}

test "a pair nothing in the set covers is unsupported" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    var member: ?*const Handle = null;
    try std.testing.expectEqual(Err.not_supported, test_sut.route(@ptrCast(&set), Format.bmp, Pixel.rgba8888, @ptrCast(&member)));
    try std.testing.expect(member == null);
}

test "supports is route without the refusal" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    var ok = false;
    try std.testing.expectEqual(Err.ok, test_sut.supports(@ptrCast(&set), Format.png, Pixel.rgba8888, &ok));
    try std.testing.expect(ok);
    try std.testing.expectEqual(Err.ok, test_sut.supports(@ptrCast(&set), Format.bmp, Pixel.rgba8888, &ok));
    try std.testing.expect(!ok);
}

test "decode sniffs, routes, and hands the member a resolved format" {
    var png_rgba = backendOf(Format.png, Pixel.rgba8888);
    var gif_rgba = backendOf(Format.gif, Pixel.rgba8888);
    const a = handleFor(&png_rgba);
    const b = handleFor(&gif_rgba);

    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&a));
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&b));

    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);
    var req = Req{
        .bytes = (&bytes).ptr,
        .byte_count = bytes.len,
        .dst = (&dst).ptr,
        .dst_bytes = dst.len,
        .want = Pixel.rgba8888,
    };
    var out: Image = .{};

    try std.testing.expectEqual(Err.ok, test_sut.decode(@ptrCast(&set), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(@as(u32, 1), png_rgba.decode_calls);
    try std.testing.expectEqual(@as(u32, 0), gif_rgba.decode_calls);
    try std.testing.expectEqual(Format.png, png_rgba.saw_format);
}

test "decode refuses bytes nothing in the set opens" {
    var backend = backendOf(Format.gif, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);
    var req = Req{
        .bytes = (&bytes).ptr,
        .byte_count = bytes.len,
        .dst = (&dst).ptr,
        .dst_bytes = dst.len,
        .want = Pixel.rgba8888,
    };
    var out: Image = .{};

    try std.testing.expectEqual(Err.not_supported, test_sut.decode(@ptrCast(&set), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(@as(u32, 0), backend.decode_calls);
}

test "the scratch budget is the widest demand and the strictest alignment" {
    var small = backendOf(Format.png, Pixel.rgba8888);
    small.caps.scratch_bytes = 256;
    small.caps.scratch_align = 4;
    var large = backendOf(Format.gif, Pixel.rgba8888);
    large.caps.scratch_bytes = 4096;
    large.caps.scratch_align = 16;
    const a = handleFor(&small);
    const b = handleFor(&large);

    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&a));
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&b));

    var bytes: u32 = 0;
    var alignment: u32 = 0;
    try std.testing.expectEqual(Err.ok, test_sut.scratchBudget(@ptrCast(&set), &bytes, &alignment));
    try std.testing.expectEqual(@as(u32, 4096), bytes);
    try std.testing.expectEqual(@as(u32, 16), alignment);
}

test "a set where nothing needs scratch budgets nothing" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    var bytes: u32 = 0;
    var alignment: u32 = 0;
    try std.testing.expectEqual(Err.ok, test_sut.scratchBudget(@ptrCast(&set), &bytes, &alignment));
    try std.testing.expectEqual(@as(u32, 0), bytes);
}

test "probe names the geometry and the member that would take it" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    const bytes = pngOf(320, 200);
    var geom: Geom = .{};
    var member: ?*const Handle = null;
    try std.testing.expectEqual(Err.ok, test_sut.probe(@ptrCast(&set), &bytes, Pixel.rgba8888, @ptrCast(&geom), @ptrCast(&member)));
    try std.testing.expectEqual(@as(u32, 320), geom.width_px);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&backend)), member.?.ctx);
}

test "probe leaves the member slot empty on a refusal" {
    var backend = backendOf(Format.gif, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    const bytes = pngOf(320, 200);
    var geom: Geom = .{};
    var member: ?*const Handle = null;
    try std.testing.expectEqual(Err.not_supported, test_sut.probe(@ptrCast(&set), &bytes, Pixel.rgba8888, @ptrCast(&geom), @ptrCast(&member)));
    try std.testing.expect(member == null);
    try std.testing.expectEqual(@as(u32, 0), geom.width_px);
}

test "probe of an empty buffer is a size fault" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    var geom: Geom = .{};
    try std.testing.expectEqual(Err.invalid_size, test_sut.probe(@ptrCast(&set), &[_]u8{}, Pixel.rgba8888, @ptrCast(&geom), null));
}

test "probe takes a null member slot" {
    var backend = backendOf(Format.png, Pixel.rgba8888);
    const dec = handleFor(&backend);
    var set = Mux{};
    _ = test_sut.add(@ptrCast(&set), @ptrCast(&dec));

    const bytes = pngOf(64, 64);
    var geom: Geom = .{};
    try std.testing.expectEqual(Err.ok, test_sut.probe(@ptrCast(&set), &bytes, Pixel.rgba8888, @ptrCast(&geom), null));
    try std.testing.expectEqual(@as(u32, 64), geom.height_px);
}

test "a corrupted member count past mux_max is rejected as invalid state" {
    var set = Mux{ .count = abi.mux_max + 1 };
    var ok = true;
    try std.testing.expectEqual(Err.invalid_state, test_sut.supports(@ptrCast(&set), Format.png, Pixel.rgba8888, &ok));
    try std.testing.expect(!ok);

    var openable: u32 = 1;
    try std.testing.expectEqual(Err.invalid_state, test_sut.formats(@ptrCast(&set), Pixel.rgba8888, &openable));
    try std.testing.expectEqual(Format.none, openable);

    var bytes: u32 = 1;
    var alignment: u32 = 1;
    try std.testing.expectEqual(Err.invalid_state, test_sut.scratchBudget(@ptrCast(&set), &bytes, &alignment));
    try std.testing.expectEqual(@as(u32, 0), bytes);

    const png = pngOf(16, 16);
    var geom: Geom = .{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.probe(@ptrCast(&set), &png, Pixel.rgba8888, &geom, null));
}
