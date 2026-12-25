// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! `fw_imgdec` backend over the vendored stb_image residue
//! (src/ra8_img_imgdec.c, RA8FW-1232).
//!
//! Zig port of the vtable, the caps record and the decode hook for
//! ra8_img_imgdec_bind(). The hook is a thin adapter: it re-checks the
//! container it was told it holds, pre-flights the geometry, runs the
//! existing stbi_load_from_memory() call against the bound arena, and
//! copies the result into the caller's surface. No decoding logic is
//! added or duplicated here.
//!
//! stb_image, the fw_imgdec fabric, the arena hooks and ra8_log stay
//! behind the extern seam; ra8_img_imgdec_bind keeps C linkage so the
//! mux and the C callers link against it exactly as before.
//!

const std = @import("std");
const codec = @import("fw_imgdec_codec");

// ---- Error codes (ra8_err; ra8_err_t is a plain
// ---- c_int in the C ABI, so these mirror the C enumerators) ----

pub const k_ra8_ok: c_int = 0;
const k_ra8_err_no_mem: c_int = 0x102;
const k_ra8_err_invalid_state: c_int = 0x104;
pub const k_ra8_err_invalid_size: c_int = 0x105;
const k_ra8_err_not_supported: c_int = 0x107;
const k_ra8_err_validation_failed: c_int = 0x501;
const k_ra8_err_null_ptr: c_int = 0x504;

// ---- Format / pixel bits ----

pub const k_ra8_imgdec_format_png: u32 = 1 << 1;
pub const k_ra8_imgdec_format_gif: u32 = 1 << 3;
pub const k_ra8_imgdec_format_bmp: u32 = 1 << 4;
pub const k_ra8_imgdec_pixel_grey8: u32 = 1 << 0;
pub const k_ra8_imgdec_pixel_rgb888: u32 = 1 << 1;
pub const k_ra8_imgdec_pixel_rgba8888: u32 = 1 << 2;

// ---- Numbers this backend publishes about itself ----

/// STBI_MAX_DIMENSIONS in stb_image_impl.c.
const k_stbdec_dim_max: u32 = 8192;
/// stb channel count: grey + alpha.
const k_stbdec_alpha_g: i32 = 2;
/// stb channel count: RGB + alpha.
const k_stbdec_alpha_c: i32 = 4;
/// Formats this backend advertises. PNG is on the list because stb is
/// the only bindable PNG decoder in the tree until libs/ra8_png exists;
/// JPEG stays off it (the first-party codec is already bound).
const k_ra8_img_imgdec_formats: u32 =
    k_ra8_imgdec_format_png | k_ra8_imgdec_format_gif | k_ra8_imgdec_format_bmp;
/// Destination layouts stb can be asked for directly.
const k_ra8_img_imgdec_pixels: u32 =
    k_ra8_imgdec_pixel_grey8 | k_ra8_imgdec_pixel_rgb888 | k_ra8_imgdec_pixel_rgba8888;
/// stb_image takes its input length as an int, so the request's byte
/// count is refused above INT_MAX rather than truncated into a short read.
const k_int32_max: u32 = 0x7FFF_FFFF;

comptime {
    // The whole surface is measured in 32 bits, so the widest frame this
    // backend admits must fit there at its fattest layout.
    std.debug.assert(@as(u64, k_stbdec_dim_max) * @as(u64, k_stbdec_dim_max) * 4 <= 0xFFFFFFFF);
    std.debug.assert(@sizeOf(c_int) >= 4);
}

// ---- Extern seam: the decode stack stays C ----

// fw_imgdec fabric (libs/fw_imgdec).
extern fn fw_imgdec_dims(bytes: [*]const u8, byte_count: u32, out: *Ra8ImgdecGeom) callconv(.c) c_int;
extern fn fw_imgdec_pixel_bytes(pixel: u32) callconv(.c) u32;

// ra8_img_arena bump allocator.
extern fn ra8_img_arena_bind(arena: *Ra8ImgArena) callconv(.c) void;
extern fn ra8_img_arena_unbind() callconv(.c) void;

// ra8_log backend entry (ra8_log_error() expands to this in ra8_log.h).
extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;

// ---- Hand-written extern mirrors (fw_imgdec.h / fw_imgdec_backend.h) ----

/// One spelling of fw_imgdec_scratch_t: the ra8_img_arena_t alias shares it.
pub const Ra8ImgArena = extern struct {
    base: ?[*]u8,
    cap: usize,
    offset: usize,
    live: usize,
    high_water: usize = 0,
};

/// Mirror of fw_imgdec_req_t.
pub const Ra8ImgdecReq = extern struct {
    bytes: ?[*]const u8,
    byte_count: u32,
    arena: ?*anyopaque,
    dst: ?[*]u8,
    dst_bytes: u32,
    dst_stride: u32,
    format: u32,
    want: u32,
};

/// Mirror of fw_imgdec_caps_t.
pub const Ra8ImgdecCaps = extern struct {
    formats: u32,
    pixels: u32,
    scratch_bytes: u32,
    scratch_align: u32,
    dim_max: u32,
    streams: bool,
};

/// Mirror of fw_imgdec_image_t.
pub const Ra8ImgdecImage = extern struct {
    width_px: u32,
    height_px: u32,
    stride: u32,
    used_bytes: u32,
    format: u32,
    pixel: u32,
    had_alpha: bool,
};

/// Mirror of fw_imgdec_geom_t.
pub const Ra8ImgdecGeom = extern struct {
    format: u32,
    width_px: u32,
    height_px: u32,
};

/// Mirror of fw_imgdec_iface (fw_imgdec_backend.h).
pub const Ra8ImgdecIface = extern struct {
    get_caps: *const fn (?*anyopaque, *Ra8ImgdecCaps) callconv(.c) c_int,
    decode: *const fn (?*anyopaque, *const Ra8ImgdecReq, *Ra8ImgdecImage) callconv(.c) c_int,
};

/// Mirror of fw_imgdec_t.
pub const Ra8Imgdec = extern struct {
    iface: ?*const Ra8ImgdecIface,
    ctx: ?*anyopaque,
};

/// Module log tag.
const s_tag_stbdec: [*:0]const u8 = "ra8_img_imgdec";

fn logErr(message: [*:0]const u8) void {
    ra8_log_emit_error(s_tag_stbdec, message);
}

// ---- Internal helpers ----

/// Verify the container and read its declared geometry, in one pass:
/// both duties the fabric leaves to a backend are answered by
/// fw_imgdec_dims(), so this asks it once rather than sniffing and then
/// probing. The container check is not ceremony: stb_image decodes JPEG
/// as happily as the three formats above, so bytes that are secretly a
/// JPEG would otherwise decode fine through a handle that does not
/// advertise it. stbi_info_from_memory() is deliberately NOT the probe
/// here: it reports failure on a GIF this backend decodes without
/// complaint, so pre-flighting through it would refuse a whole
/// advertised format.
fn internalProbe(req: *const Ra8ImgdecReq, out_w: *u32, out_h: *u32) c_int {
    const req_bytes = req.bytes orelse return k_ra8_err_null_ptr;
    var geom: Ra8ImgdecGeom = std.mem.zeroes(Ra8ImgdecGeom);
    const err = fw_imgdec_dims(req_bytes, req.byte_count, &geom);
    if (err != k_ra8_ok) {
        return err;
    }
    if (geom.format != req.format) {
        return k_ra8_err_not_supported;
    }
    if ((geom.width_px == 0) or (geom.height_px == 0) or
        (geom.width_px > k_stbdec_dim_max) or (geom.height_px > k_stbdec_dim_max))
    {
        return k_ra8_err_invalid_size;
    }
    out_w.* = geom.width_px;
    out_h.* = geom.height_px;
    return k_ra8_ok;
}

/// Decide whether the request's destination can take the surface.
/// Unlike the first-party JPEG backend, this one is free to honour a
/// padded dst_stride: it copies row by row out of stb's own buffer, so
/// a wider stride costs an offset per row and nothing else. Only a
/// stride narrower than one packed row is impossible to satisfy. The
/// last row occupies a packed row, not a strided one: a destination
/// sized exactly to the image must not be refused over padding it never
/// uses.
pub fn internalDstOk(req: *const Ra8ImgdecReq, rows: u32, packed_row: u32, out_need: *u32) c_int {
    if (rows == 0 or packed_row == 0) {
        return k_ra8_err_invalid_size;
    }
    const stride: u32 = if (req.dst_stride != 0) req.dst_stride else packed_row;
    if (stride < packed_row) {
        return k_ra8_err_invalid_size;
    }
    const need: u64 = (@as(u64, rows) - 1) * @as(u64, stride) + @as(u64, packed_row);
    if (need > @as(u64, req.dst_bytes)) {
        return k_ra8_err_invalid_size;
    }
    out_need.* = @intCast(need);
    return k_ra8_ok;
}

fn mapCodecErr(err: codec.DecodeError) c_int {
    return switch (err) {
        error.OutOfScratch => k_ra8_err_no_mem,
        error.DestinationTooSmall, error.InvalidDimensions => k_ra8_err_invalid_size,
        else => k_ra8_err_not_supported,
    };
}

const RowCopyCtx = struct {
    dst: [*]u8,
    stride: usize,
    height: u32,
    packed_row: usize,
    cap: usize,
};

fn copyDecodedRow(raw_ctx: ?*anyopaque, row_y: u32, row: []const u8) codec.DecodeError!void {
    const raw = raw_ctx orelse return error.CorruptData;
    const ctx: *RowCopyCtx = @ptrCast(@alignCast(raw));
    if (row_y >= ctx.height) return error.CorruptData;
    const off = std.math.mul(usize, @as(usize, row_y), ctx.stride) catch return error.DestinationTooSmall;
    if (row.len != ctx.packed_row or off > ctx.cap or ctx.packed_row > ctx.cap - off) return error.DestinationTooSmall;
    @memcpy(ctx.dst[off .. off + ctx.packed_row], row);
}

pub const TailSlice = struct {
    tail_off: usize,
    tail: Ra8ImgArena,
};

/// Partition caller's arena into its intact aligned prefix and stb scratch tail.
///
/// Caller allocations occupying `[0 .. caller.offset)` are preserved untouched;
/// the unused suffix starting at the next 16-byte address becomes stb's
/// transient scratch arena for one decode.
pub fn internalCarveTail(caller: *const Ra8ImgArena) ?TailSlice {
    const base_ptr = caller.base orelse return null;
    const used = caller.offset;
    if ((used >= caller.cap) or (used > (std.math.maxInt(usize) - 15))) {
        return null;
    }
    const cur_addr = @intFromPtr(base_ptr) +% used;
    const pad: usize = (16 -% (cur_addr & 15)) & 15;
    const rem = caller.cap - used;
    if (pad >= rem) {
        return null;
    }
    const tail_off = used + pad;
    return .{
        .tail_off = tail_off,
        .tail = .{
            .base = base_ptr + tail_off,
            .cap = caller.cap - tail_off,
            .offset = 0,
            .live = 0,
            .high_water = 0,
        },
    };
}

/// Unbind stb's temporary tail arena and fold peak usage into caller high_water
/// without disturbing caller prefix `offset` or `live` bookkeeping.
pub fn internalReleaseTail(caller: *Ra8ImgArena, tail_off: usize, tail: *const Ra8ImgArena) void {
    ra8_img_arena_unbind();
    const peak = tail_off +| tail.high_water;
    if (peak > caller.high_water) {
        caller.high_water = peak;
    }
}

/// Report this backend's static capabilities. The arena came through the
/// binder, not the request, so scratch_bytes is the literal truth about
/// req->arena: this backend draws nothing from it.
pub fn internalCaps(ctx: ?*anyopaque, out: *Ra8ImgdecCaps) callconv(.c) c_int {
    _ = ctx;
    out.formats = k_ra8_img_imgdec_formats;
    out.pixels = k_ra8_img_imgdec_pixels;
    out.scratch_bytes = 0;
    out.scratch_align = 0;
    out.dim_max = k_stbdec_dim_max;
    out.streams = false;
    return k_ra8_ok;
}

/// Decode one PNG, GIF or BMP into the request's destination surface.
/// Verifies the container, pre-flights the geometry and the destination,
/// then binds the unused aligned tail of the arena recorded at
/// ra8_img_imgdec_bind() time and calls stbi_load_from_memory() asking for
/// exactly the layout req->want names. stb's buffer is copied into req->dst
/// and the temporary tail arena is unbound on every return path, success or
/// failure, leaving any caller-carved destination prefix in scratch intact.
fn internalDecode(ctx: ?*anyopaque, req: *const Ra8ImgdecReq, out: *Ra8ImgdecImage) callconv(.c) c_int {
    const arena_ptr = ctx orelse return k_ra8_err_invalid_state;
    const arena: *Ra8ImgArena = @ptrCast(@alignCast(arena_ptr));
    if (req.byte_count > k_int32_max) {
        return k_ra8_err_invalid_size;
    }

    var src_w: u32 = 0;
    var src_h: u32 = 0;
    const geom = internalProbe(req, &src_w, &src_h);
    if (geom != k_ra8_ok) {
        logErr("decode: header rejected");
        return geom;
    }

    const req_bytes = req.bytes orelse return k_ra8_err_null_ptr;
    const req_dst = req.dst orelse return k_ra8_err_null_ptr;
    const bpp = fw_imgdec_pixel_bytes(req.want);
    const packed_row = std.math.mul(u32, src_w, bpp) catch return k_ra8_err_invalid_size;
    var need: u32 = 0;
    const fits = internalDstOk(req, src_h, packed_row, &need);
    if (fits != k_ra8_ok) {
        logErr("decode: destination cannot hold the surface");
        return fits;
    }

    var carved = internalCarveTail(arena) orelse {
        logErr("decode: no arena tail room for stb scratch");
        return k_ra8_err_no_mem;
    };
    const tail_base = carved.tail.base orelse {
        internalReleaseTail(arena, carved.tail_off, &carved.tail);
        return k_ra8_err_no_mem;
    };

    const px_fmt: codec.PixelFormat = switch (bpp) {
        1 => .gray8,
        3 => .rgb888,
        4 => .rgba8888,
        else => {
            internalReleaseTail(arena, carved.tail_off, &carved.tail);
            return k_ra8_err_not_supported;
        },
    };
    const stride: u32 = if (req.dst_stride != 0) req.dst_stride else packed_row;
    var scratch = codec.ScratchArena.init(tail_base[0..carved.tail.cap]);
    var row_ctx = RowCopyCtx{
        .dst = req_dst,
        .stride = stride,
        .height = src_h,
        .packed_row = packed_row,
        .cap = req.dst_bytes,
    };
    const info = codec.decodeRowsSelected(
        req_bytes[0..req.byte_count],
        &scratch,
        .{ .pixel_format = px_fmt },
        .{ .ctx = &row_ctx, .on_row = copyDecodedRow },
        false,
    ) catch |err| {
        carved.tail.high_water = scratch.high_water;
        internalReleaseTail(arena, carved.tail_off, &carved.tail);
        logErr("decode: fw_imgdec refused the image");
        return mapCodecErr(err);
    };
    carved.tail.high_water = scratch.high_water;
    internalReleaseTail(arena, carved.tail_off, &carved.tail);

    if (info.width != src_w or info.height != src_h) {
        logErr("decode: decoded geometry disagrees with the header");
        return k_ra8_err_validation_failed;
    }

    out.width_px = src_w;
    out.height_px = src_h;
    out.stride = stride;
    out.used_bytes = need;
    out.format = req.format;
    out.pixel = req.want;
    const compat_comp: u32 = if (info.format == .gif) 4 else info.components;
    out.had_alpha = (compat_comp == k_stbdec_alpha_g) or (compat_comp == k_stbdec_alpha_c);
    return k_ra8_ok;
}

/// The one vtable instance; never per handle.
const s_iface: Ra8ImgdecIface = .{ .get_caps = internalCaps, .decode = internalDecode };

// ---- Public entry point ----

/// Implementation of ra8_img_imgdec_bind(): fill
/// out with this module's vtable and record scratch as the arena every
/// decode through out will bump.
pub fn ra8_img_imgdec_bind(out: ?*Ra8Imgdec, scratch: ?*Ra8ImgArena) callconv(.c) c_int {
    const handle = out orelse {
        logErr("bind: null handle");
        return k_ra8_err_null_ptr;
    };
    const scr = scratch orelse {
        logErr("bind: null scratch");
        return k_ra8_err_null_ptr;
    };
    handle.iface = &s_iface;
    handle.ctx = scr;
    return k_ra8_ok;
}

test "ra8_img_imgdec guards zero rows/row-width and null row-copy context" {
    const testing = std.testing;
    const req = Ra8ImgdecReq{
        .bytes = null,
        .byte_count = 0,
        .arena = null,
        .dst = null,
        .dst_bytes = 64,
        .dst_stride = 0,
        .format = k_ra8_imgdec_format_png,
        .want = k_ra8_imgdec_pixel_rgb888,
    };
    var need: u32 = 99;
    try testing.expectEqual(k_ra8_err_invalid_size, internalDstOk(&req, 0, 12, &need));
    try testing.expectEqual(k_ra8_err_invalid_size, internalDstOk(&req, 4, 0, &need));
    try testing.expectError(error.CorruptData, copyDecodedRow(null, 0, &.{}));

    var dst: [8]u8 = @splat(0);
    var ctx = RowCopyCtx{ .dst = &dst, .stride = 4, .height = 2, .packed_row = 4, .cap = 6 };
    try testing.expectError(error.DestinationTooSmall, copyDecodedRow(&ctx, 1, &.{ 1, 2, 3, 4 }));
}
