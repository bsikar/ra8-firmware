//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The seam itself: validate a request, refuse anything the bound backend did
//! not advertise, and only then dispatch.
//!
//! These entries return a bare `ra8_err_t` rather than a Zig error set. A
//! backend's `get_caps` or `decode` may answer with any code in the tree and
//! the fabric hands it back untranslated, which a closed error set cannot do.

const abi = @import("types.zig");
const arena = @import("arena.zig");
const dims_mod = @import("dims.zig");
const sniff_mod = @import("sniff.zig");
const vocab = @import("vocab.zig");

const Caps = abi.Caps;
const Err = vocab.Err;
const Format = vocab.Format;
const Geom = abi.Geom;
const Handle = abi.Handle;
const Image = abi.Image;
const Pixel = vocab.Pixel;
const Req = abi.Req;

/// The ring-below seam, re-exported so a caller binds one without reaching
/// past this file.
pub const Ops = arena.Ops;

/// The backend's capability record, rejected unless it describes something
/// usable: a non-empty subset of each mask and a size limit within the
/// fabric's own.
pub fn fetchCaps(dec: *const Handle, out: *Caps) u16 {
    out.* = .{};

    const iface = dec.iface orelse return Err.not_initialized;
    const get_caps = iface.get_caps orelse return Err.invalid_state;

    var caps: Caps = .{};
    const err = get_caps(dec.ctx, &caps);
    if (err != Err.ok) return err;

    const formats_ok = caps.formats != 0 and (caps.formats & ~Format.mask) == 0;
    const pixels_ok = caps.pixels != 0 and (caps.pixels & ~Pixel.mask) == 0;
    const dim_ok = caps.dim_max != 0 and caps.dim_max <= vocab.Limits.dim_max;
    if (!formats_ok or !pixels_ok or !dim_ok) return Err.invalid_state;

    out.* = caps;
    return Err.ok;
}

/// Whether the backend opens `format` into `pixel`.
pub fn supports(dec: *const Handle, format: u32, pixel: u32, out_ok: *bool) u16 {
    out_ok.* = false;

    if (!vocab.oneDefinedBit(format, Format.mask) or !vocab.oneDefinedBit(pixel, Pixel.mask)) {
        return Err.invalid_arg;
    }

    var caps: Caps = .{};
    const err = fetchCaps(dec, &caps);
    if (err != Err.ok) return err;

    out_ok.* = (format & caps.formats) != 0 and (pixel & caps.pixels) != 0;
    return Err.ok;
}

/// The argument contract a backend is spared re-checking.
fn checkReq(req: *const Req) u16 {
    if (req.bytes == null or req.dst == null) return Err.null_ptr;
    if (req.byte_count == 0 or req.dst_bytes == 0) return Err.invalid_size;
    if (!vocab.oneDefinedBit(req.want, Pixel.mask)) return Err.invalid_arg;
    if (req.format != Format.none and !vocab.oneDefinedBit(req.format, Format.mask)) {
        return Err.invalid_arg;
    }

    const bpp = vocab.pixelBytes(req.want);
    if (req.dst_stride != 0 and req.dst_stride < bpp) return Err.invalid_size;
    if (req.dst_bytes < bpp) return Err.invalid_size;
    return Err.ok;
}

/// A declared format is checked, never trusted; `Format.none` asks the fabric
/// to sniff instead.
fn resolveFormat(req: *const Req, out: *u32) u16 {
    if (req.format != Format.none) {
        out.* = req.format;
        return Err.ok;
    }

    const bytes_ptr = req.bytes orelse return Err.null_ptr;
    const bytes = bytes_ptr[0..req.byte_count];
    out.* = sniff_mod.sniff(bytes) catch return Err.not_supported;
    return Err.ok;
}

/// The capability gate, including the scratch the backend said it needs.
fn checkAgainstCaps(req: *const Req, caps: *const Caps, format: u32, ops: arena.Ops) u16 {
    if ((req.want & caps.pixels) == 0) return Err.not_supported;
    if ((format & caps.formats) == 0) return Err.not_supported;
    if (caps.scratch_bytes == 0) return Err.ok;

    if (req.arena == null) return Err.invalid_state;

    var remaining: u32 = 0;
    const err = ops.remaining(req.arena, &remaining);
    if (err != Err.ok) return err;
    if (remaining < caps.scratch_bytes) return Err.no_mem;
    return Err.ok;
}

/// Decode `req` through the bound backend.
pub fn decode(dec: *const Handle, req: *const Req, out: *Image, ops: arena.Ops) u16 {
    out.* = .{};

    var caps: Caps = .{};
    const caps_err = fetchCaps(dec, &caps);
    if (caps_err != Err.ok) return caps_err;

    const iface = dec.iface orelse return Err.not_initialized;
    const decode_fn = iface.decode orelse return Err.invalid_state;

    const req_err = checkReq(req);
    if (req_err != Err.ok) return req_err;

    var format: u32 = Format.none;
    const format_err = resolveFormat(req, &format);
    if (format_err != Err.ok) return format_err;

    const gate_err = checkAgainstCaps(req, &caps, format, ops);
    if (gate_err != Err.ok) return gate_err;

    var resolved = req.*;
    resolved.format = format;

    const err = decode_fn(dec.ctx, &resolved, out);
    if (err != Err.ok) out.* = .{};
    return err;
}

/// Can this backend take these bytes, and how big does the image say it is.
///
/// `dim_max` is enforced here and nowhere else: `decode` has no geometry until
/// a backend has already parsed the header.
pub fn probe(dec: *const Handle, bytes: []const u8, out: *Geom) u16 {
    out.* = .{};

    var caps: Caps = .{};
    const caps_err = fetchCaps(dec, &caps);
    if (caps_err != Err.ok) return caps_err;

    const geom = dims_mod.dims(bytes) catch |fault| {
        // Two doors into the seam answer unrecognised bytes the same way.
        if (fault == vocab.Fault.NotFound) return Err.not_supported;
        return vocab.faultCode(fault);
    };

    if ((geom.format & caps.formats) == 0) return Err.not_supported;
    if (geom.width_px > caps.dim_max or geom.height_px > caps.dim_max) {
        return Err.not_supported;
    }

    out.* = geom;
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
const tiny = test_sut.Ops{ .remaining = remainingTiny, .carve = carveRefuses };
const failing = test_sut.Ops{ .remaining = remainingFails, .carve = carveRefuses };

test "an unbound handle is not initialised" {
    const dec = Handle{};
    var caps: Caps = .{};
    try std.testing.expectEqual(Err.not_initialized, test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));
}

test "a vtable with no caps entry is an unusable state" {
    const empty_iface = Iface{};
    const dec = Handle{ .iface = &empty_iface };
    var caps: Caps = .{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));
}

test "a capability record is read back whole" {
    var backend = plainBackend();
    backend.caps.scratch_bytes = 512;
    const dec = handleFor(&backend);
    var caps: Caps = .{};
    try std.testing.expectEqual(Err.ok, test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));
    try std.testing.expectEqual(@as(u32, 512), caps.scratch_bytes);
    try std.testing.expectEqual(Format.png, caps.formats);
}

test "an empty or out-of-range capability record is refused" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    var caps: Caps = .{};

    backend.caps.formats = 0;
    try std.testing.expectEqual(Err.invalid_state, test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));

    backend.caps = plainBackend().caps;
    backend.caps.pixels = 0;
    try std.testing.expectEqual(Err.invalid_state, test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));

    backend.caps = plainBackend().caps;
    backend.caps.dim_max = 0;
    try std.testing.expectEqual(Err.invalid_state, test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));

    backend.caps = plainBackend().caps;
    backend.caps.dim_max = 16385;
    try std.testing.expectEqual(Err.invalid_state, test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));
}

test "a bit outside the defined mask is an unusable record" {
    var backend = plainBackend();
    backend.caps.formats = 1 << 6;
    const dec = handleFor(&backend);
    var caps: Caps = .{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));
}

test "a backend's own error code travels back untranslated" {
    var backend = plainBackend();
    backend.caps_err = 0x4242;
    const dec = handleFor(&backend);
    var caps: Caps = .{};
    try std.testing.expectEqual(@as(u16, 0x4242), test_sut.fetchCaps(@ptrCast(&dec), @ptrCast(&caps)));
}

test "supports answers only for a pair the backend advertised" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    var ok = true;

    try std.testing.expectEqual(Err.ok, test_sut.supports(@ptrCast(&dec), Format.png, Pixel.rgba8888, &ok));
    try std.testing.expect(ok);

    try std.testing.expectEqual(Err.ok, test_sut.supports(@ptrCast(&dec), Format.gif, Pixel.rgba8888, &ok));
    try std.testing.expect(!ok);

    try std.testing.expectEqual(Err.ok, test_sut.supports(@ptrCast(&dec), Format.png, Pixel.grey8, &ok));
    try std.testing.expect(!ok);
}

test "supports needs exactly one defined bit on each side" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    var ok = true;

    try std.testing.expectEqual(Err.invalid_arg, test_sut.supports(@ptrCast(&dec), 0, Pixel.rgba8888, &ok));
    try std.testing.expect(!ok);
    try std.testing.expectEqual(Err.invalid_arg, test_sut.supports(@ptrCast(&dec), Format.png | Format.gif, Pixel.rgba8888, &ok));
    try std.testing.expectEqual(Err.invalid_arg, test_sut.supports(@ptrCast(&dec), Format.png, 0, &ok));
    try std.testing.expectEqual(Err.invalid_arg, test_sut.supports(@ptrCast(&dec), Format.png, 1 << 3, &ok));
}

fn reqFor(bytes: []const u8, dst: []u8) Req {
    return .{
        .bytes = bytes.ptr,
        .byte_count = @intCast(bytes.len),
        .dst = dst.ptr,
        .dst_bytes = @intCast(dst.len),
        .want = Pixel.rgba8888,
    };
}

test "a declared format the backend opens reaches it unchanged" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    req.format = Format.png;
    var out: Image = .{};
    try std.testing.expectEqual(Err.ok, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(@as(u32, 1), backend.decode_calls);
    try std.testing.expectEqual(Format.png, backend.saw_format);
}

test "format none is sniffed and the backend is handed the resolved bit" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    var out: Image = .{};
    try std.testing.expectEqual(Err.ok, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(Format.png, backend.saw_format);
}

test "bytes carrying no signature are unsupported, never handed on" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = [_]u8{ 1, 2, 3, 4 };
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    var out: Image = .{};
    try std.testing.expectEqual(Err.not_supported, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(@as(u32, 0), backend.decode_calls);
}

test "a format the backend did not advertise never reaches it" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    var bytes: [10]u8 = @splat(0);
    @memcpy(bytes[0..6], "GIF89a");
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    var out: Image = .{};
    try std.testing.expectEqual(Err.not_supported, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(@as(u32, 0), backend.decode_calls);
}

test "a pixel layout the backend cannot write never reaches it" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    req.want = Pixel.grey8;
    var out: Image = .{};
    try std.testing.expectEqual(Err.not_supported, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(@as(u32, 0), backend.decode_calls);
}

test "the request contract is checked before any dispatch" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);
    var out: Image = .{};

    var req = reqFor(&bytes, &dst);
    req.bytes = null;
    try std.testing.expectEqual(Err.null_ptr, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));

    req = reqFor(&bytes, &dst);
    req.byte_count = 0;
    try std.testing.expectEqual(Err.invalid_size, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));

    req = reqFor(&bytes, &dst);
    req.want = 0;
    try std.testing.expectEqual(Err.invalid_arg, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));

    req = reqFor(&bytes, &dst);
    req.format = Format.png | Format.gif;
    try std.testing.expectEqual(Err.invalid_arg, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));

    try std.testing.expectEqual(@as(u32, 0), backend.decode_calls);
}

test "a stride or destination too small for one pixel is a size fault" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);
    var out: Image = .{};

    var req = reqFor(&bytes, &dst);
    req.dst_stride = 3;
    try std.testing.expectEqual(Err.invalid_size, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));

    req = reqFor(&bytes, dst[0..2]);
    try std.testing.expectEqual(Err.invalid_size, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
}

test "a backend that needs scratch is refused a request with no arena" {
    var backend = plainBackend();
    backend.caps.scratch_bytes = 1024;
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    var out: Image = .{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
}

test "an arena too small for the advertised scratch is out of memory" {
    var backend = plainBackend();
    backend.caps.scratch_bytes = 1024;
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    req.arena = &dummy_arena;
    var out: Image = .{};
    try std.testing.expectEqual(Err.no_mem, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), tiny));
}

test "the arena's own error code travels back untranslated" {
    var backend = plainBackend();
    backend.caps.scratch_bytes = 16;
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    req.arena = &dummy_arena;
    var out: Image = .{};
    try std.testing.expectEqual(@as(u16, 0x4343), test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), failing));
}

test "a backend that needs no scratch is never asked about the arena" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);

    arena_seen = 0;
    var req = reqFor(&bytes, &dst);
    var out: Image = .{};
    _ = test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty);
    try std.testing.expectEqual(@as(u32, 0), arena_seen);
}

test "a failed decode leaves the result zeroed, not half written" {
    var backend = plainBackend();
    backend.decode_err = Err.invalid_state;
    backend.produced = .{ .width_px = 99, .height_px = 99 };
    const dec = handleFor(&backend);
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);

    var req = reqFor(&bytes, &dst);
    var out: Image = .{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(@as(u32, 0), out.width_px);
}

test "probe answers geometry for a container the backend opens" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = pngOf(320, 200);

    var geom: Geom = .{};
    try std.testing.expectEqual(Err.ok, test_sut.probe(@ptrCast(&dec), &bytes, @ptrCast(&geom)));
    try std.testing.expectEqual(@as(u32, 320), geom.width_px);
    try std.testing.expectEqual(Format.png, geom.format);
}

test "probe reports unrecognised bytes the way decode does, not the way dims does" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    var geom: Geom = .{};
    try std.testing.expectEqual(Err.not_supported, test_sut.probe(@ptrCast(&dec), &[_]u8{ 1, 2, 3 }, @ptrCast(&geom)));
}

test "probe enforces the backend's own dim_max, which decode cannot" {
    var backend = plainBackend();
    backend.caps.dim_max = 256;
    const dec = handleFor(&backend);
    const bytes = pngOf(320, 200);

    var geom: Geom = .{};
    try std.testing.expectEqual(Err.not_supported, test_sut.probe(@ptrCast(&dec), &bytes, @ptrCast(&geom)));
    try std.testing.expectEqual(@as(u32, 0), geom.width_px);
}

test "probe refuses a container this backend does not advertise" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    var bytes: [10]u8 = @splat(0);
    @memcpy(bytes[0..6], "GIF89a");
    bytes[6] = 4;
    bytes[8] = 4;

    var geom: Geom = .{};
    try std.testing.expectEqual(Err.not_supported, test_sut.probe(@ptrCast(&dec), &bytes, @ptrCast(&geom)));
}

test "a declared dimension out of range keeps the dims size fault" {
    var backend = plainBackend();
    const dec = handleFor(&backend);
    const bytes = pngOf(0, 200);

    var geom: Geom = .{};
    try std.testing.expectEqual(Err.invalid_size, test_sut.probe(@ptrCast(&dec), &bytes, @ptrCast(&geom)));
}

test "a vtable with get_caps but null decode returns invalid_state cleanly" {
    var backend = plainBackend();
    const partial_iface = Iface{ .get_caps = Backend.getCaps, .decode = null };
    const dec = Handle{ .iface = &partial_iface, .ctx = &backend };
    const bytes = pngOf(16, 16);
    var dst: [64]u8 = @splat(0);
    var req = reqFor(&bytes, &dst);
    var out: Image = .{ .width_px = 42 };
    try std.testing.expectEqual(Err.invalid_state, test_sut.decode(@ptrCast(&dec), @ptrCast(&req), @ptrCast(&out), plenty));
    try std.testing.expectEqual(@as(u32, 0), out.width_px);
}
