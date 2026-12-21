// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Viewport state machine for the tap-to-zoom image viewer (RA8FW-1253).
//!
//! Port of the pure geometry core of zoom.c: the magnified-plane axis window,
//! the dimension bound, the saturating anchor add and the anchor clamp. Pure
//! integer arithmetic with no MMIO and no allocation, so it behaves identically
//! on the unit-test host, in ra8_emulator and on silicon. The strip composite
//! stays in zoom_render.zig (RA8FW-1260) and the zoom_view_* C ABI seams live
//! in zoom_abi.zig.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");

/// Viewport fraction retained across a pan step (k_zoom_overlap_div).
pub const overlap_div: i32 = 8;
/// Ladder multiplier: doubling, not increment (k_zoom_scale_dbl).
pub const scale_dbl: i32 = 2;
/// Ladder floor (k_zoom_scale_min).
pub const scale_min: i32 = 1;
/// Engine ceiling on integer magnification (k_zoom_scale_max).
pub const scale_max: i32 = 8;
/// Largest source dimension the engine addresses (k_zoom_dim_max).
pub const dim_max: u32 = 65535;
/// Destination rows composited per strip (k_zoom_strip_rows_max).
pub const strip_rows_max: u32 = 32;
/// Letterbox fill (k_zoom_bg_gray): white, an exact 16-level palette step.
pub const bg_gray: u8 = 255;
/// Settle window that promotes a fast flush to quality GC16 (ms).
pub const settle_ms: u32 = 350;

/// One axis of the magnified plane: the destination window (d0..d1) in
/// magnified-plane pixels and the source span (s0, count) it samples.
pub const Axis = extern struct {
    d0: i32 = 0,
    d1: i32 = 0,
    s0: u32 = 0,
    count: u32 = 0,
};

/// Clip the magnified plane to the viewport window and compute the source
/// span it samples (priv_zoom_axis). `anchor` is the magnified-plane
/// coordinate at viewport offset 0, `extent` the viewport size in destination
/// pixels, `src_dim * scale` the magnified-plane extent on this axis.
pub fn axis(anchor: i32, extent: i32, scale: i32, src_dim: i32) Axis {
    if (scale <= 0 or src_dim <= 0 or extent <= 0) return .{ .d0 = 0, .d1 = 0, .s0 = 0, .count = 0 };
    const anchor64: i64 = anchor;
    const extent64: i64 = extent;
    const scale64: i64 = scale;
    const plane64: i64 = @as(i64, src_dim) * scale64;
    var d0: i64 = -anchor64;
    if (d0 < 0) d0 = 0;
    var d1: i64 = plane64 - anchor64;
    if (d1 > extent64) d1 = extent64;
    if (d1 < d0) d1 = d0;
    var out = Axis{
        .d0 = @intCast(std.math.clamp(d0, @as(i64, 0), @as(i64, std.math.maxInt(i32)))),
        .d1 = @intCast(std.math.clamp(d1, @as(i64, 0), @as(i64, std.math.maxInt(i32)))),
        .s0 = 0,
    };
    if (d1 <= d0) {
        out.count = 0;
        return out;
    }
    const s0: i64 = @divTrunc(anchor64 + d0, scale64);
    const s1: i64 = @divTrunc(anchor64 + d1 - 1, scale64);
    out.s0 = @intCast(std.math.clamp(s0, @as(i64, 0), @as(i64, std.math.maxInt(u32))));
    out.count = @intCast(std.math.clamp(s1 - s0 + 1, @as(i64, 0), @as(i64, std.math.maxInt(u32))));
    return out;
}

/// Whether a source dimension is inside the engine's addressable range
/// (internal_dim_ok). Zero has no pixels to magnify; past the cap the
/// magnified plane could overflow at maximum zoom.
pub fn dimOk(dim: u32) bool {
    return dim != 0 and dim <= dim_max;
}

/// Saturating signed addition (internal_sat_add). A pan delta is
/// caller-supplied and may be arbitrary, so the anchor addition is done in
/// 64 bits and clamped rather than allowed to wrap.
pub fn satAdd(a: i32, b: i32) i32 {
    const sum: i64 = @as(i64, a) + @as(i64, b);
    if (sum > std.math.maxInt(i32)) {
        return std.math.maxInt(i32);
    }
    if (sum < std.math.minInt(i32)) {
        return std.math.minInt(i32);
    }
    return @intCast(sum);
}

/// Clamp one anchor against the magnified plane and the viewport extent
/// (internal_clamp_anchor). When the magnified image is bigger than the
/// viewport the anchor is held inside [0, plane - extent]; when it is
/// smaller the image is centred and the anchor goes negative, which the
/// render reads as a letterbox.
pub fn clampAnchor(anchor: i32, plane: i32, extent: i32) i32 {
    const plane64: i64 = plane;
    const extent64: i64 = extent;
    if (plane64 <= extent64) {
        const c = -@divTrunc(extent64 - plane64, 2);
        return @intCast(std.math.clamp(c, @as(i64, std.math.minInt(i32)), @as(i64, std.math.maxInt(i32))));
    }
    if (anchor < 0) return 0;
    const hi = plane64 - extent64;
    if (@as(i64, anchor) > hi) {
        return @intCast(@min(hi, @as(i64, std.math.maxInt(i32))));
    }
    return anchor;
}

/// One axis-aligned rectangle in framebuffer pixel coordinates
/// (fw_ui_rect_t): inclusive on the top-left corner, exclusive on the
/// bottom-right, so w = h = 0 contains no points.
pub const Rect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

/// The gray8 sub-rectangle reader behind a bound source (zoom_read_fn):
/// the typed error seam, carrying the exact C signature.
pub const ReadFn = ?*const fn (?*anyopaque, u32, u32, u32, u32, [*]u8, u32) callconv(.c) Err;

/// A magnifiable full-resolution image behind the gray8 sub-rect seam
/// (zoom_source_t): the reader function, its context, and the extent.
pub const Source = extern struct {
    read: ReadFn = null,
    ctx: ?*anyopaque = null,
    width: u32 = 0,
    height: u32 = 0,
};

/// Caller-owned composite buffers, the module's entire memory footprint
/// (zoom_scratch_t): one source row, one destination strip in gray8, and
/// the same strip packed to 4 bpp.
pub const Scratch = extern struct {
    row: ?[*]u8 = null,
    row_cap: u32 = 0,
    strip: ?[*]u8 = null,
    strip_cap: u32 = 0,
    packed_buf: ?[*]u8 = null,
    packed_cap: u32 = 0,
};

/// The waveform a owed flush should use (zoom_refresh_t).
pub const Refresh = enum(u8) {
    /// Interactive burst: panel A2 (bi-level, fast).
    fast = 0,
    /// Settled: panel GC16 (all 16 levels, slow).
    quality = 1,
};

/// The waveform scheduling policy (zoom_policy_t).
pub const Policy = enum(u8) {
    /// Fast during a burst, quality once settled.
    responsive = 0,
    /// Always quality; no bi-level frame is shown.
    quality = 1,
};

/// Live viewport: where it is looking, how magnified, and what it owes the
/// panel (zoom_view_t). Opaque by convention: read it through the accessor
/// functions, never write the fields directly. The two anchor fields are in
/// magnified-plane coordinates, so anchor_x + c is the plane column shown
/// at destination column c and (anchor_x + c) / scale is the source column.
pub const View = extern struct {
    src: Source = .{},
    scratch: Scratch = .{},
    dst: Rect = .{},
    anchor_x: i32 = 0,
    anchor_y: i32 = 0,
    last_input_ms: u32 = 0,
    settle_ms: u16 = 0,
    strip_rows: u16 = 0,
    scale: u8 = 0,
    scale_max: u8 = 0,
    policy: Policy = .responsive,
    pending_kind: Refresh = .fast,
    pending: bool = false,
    settle_armed: bool = false,
    active: bool = false,
    /// Tone curve adopted from the config (null = flat even palette); the
    /// typed fw_gfx_tone_map_t seam lands with the view ABI slice.
    tone: ?*const anyopaque = null,
};

/// The open request (zoom_view_cfg_t): what the caller wants at open
/// time. Carries the opening focus and scale the live view is derived from;
/// the view keeps only what survives the open.
pub const Cfg = extern struct {
    src: Source = .{},
    scratch: Scratch = .{},
    dst: Rect = .{},
    scale: u8 = 0,
    scale_max: u8 = 0,
    policy: Policy = .responsive,
    settle_ms: u16 = 0,
    focus_x: i32 = 0,
    focus_y: i32 = 0,
    tone: ?*const anyopaque = null,
};

/// Re-establish the clamp invariant on an open view (internal_reclamp). The
/// one place every mutation site re-clamps through: an open, a scale
/// change, a pan, a rebind onto a differently-sized page. `v.scale` is
/// already the scale the anchors should be clamped for.
pub fn reclamp(v: *View) void {
    const scale: i32 = v.scale;
    v.anchor_x = clampAnchor(v.anchor_x, @as(i32, @intCast(v.src.width)) * scale, v.dst.w);
    v.anchor_y = clampAnchor(v.anchor_y, @as(i32, @intCast(v.src.height)) * scale, v.dst.h);
}

/// Record an interactive viewport change and schedule the flush it owes
/// (internal_touch). The one place the dirty flag and the waveform class
/// are set: under the responsive policy an interactive change owes a fast
/// (bi-level) flush and arms the settle timer; under the quality policy it
/// owes a full 16-level flush and arms nothing.
pub fn touch(v: *View, now_ms: u32) void {
    const responsive = v.policy == .responsive;
    v.last_input_ms = now_ms;
    v.pending = true;
    v.pending_kind = if (responsive) .fast else .quality;
    v.settle_armed = responsive;
}

/// Close a view and drop everything it owes (zoom_view_close). A closed
/// view keeps its geometry so the caller can still read where it was.
pub fn close(v: *View) void {
    v.active = false;
    v.pending = false;
    v.settle_armed = false;
}

/// Whether the view is open (zoom_view_active).
pub fn isActive(v: *const View) bool {
    return v.active;
}

/// C ABI parity error codes (ra8_err_t): the fixture pins ok==0,
/// invalid_arg==0x103, no_mem==0x102, null_ptr==0x504. The invalid_state
/// code arrives with the open/rebind/invalidate slice.
pub const Err = enum(u32) {
    ok = 0x000,
    no_mem = 0x102,
    invalid_arg = 0x103,
    null_ptr = 0x504,
    invalid_state = 0x104,
    out_of_range = 0x208,
    invalid_size = 0x105, // k_ra8_err_invalid_size: the tiles adapter surfaces it (tile geometry mismatch).
    not_supported = 0x107, // k_ra8_err_not_supported: adapters surface it (zoom_book SVG reject).
    hw_error = 0x204, // k_ra8_err_hw_error: the render pipeline surfaces it (gfx blit/dither).

    pub fn fromCode(code: anytype) Err {
        return std.enums.fromInt(Err, @as(u32, code)) orelse .hw_error;
    }
};

/// Component tag for the module's log lines (zoom.c s_tag).
const s_tag: [*:0]const u8 = "zoom";

pub const LogFn = *const fn (msg: []const u8) void;
pub var log_hook: ?LogFn = null;

pub inline fn emitLogTag(tag: [*:0]const u8, msg: [*:0]const u8) void {
    if (log_hook) |f| {
        f(std.mem.span(msg));
    } else if (!builtin.is_test) {
        fw_core.log.emitError(tag, msg);
    }
}

pub fn logErr(comptime msg: [:0]const u8) void {
    emitLogTag(s_tag, msg.ptr);
}

/// The view's required pointers must all be live (internal_cfg_ptrs_ok).
pub fn cfgPtrsOk(cfg: *const Cfg) Err {
    if (cfg.src.read == null) {
        logErr("source read seam must not be nullptr");
        return .null_ptr;
    }
    if (cfg.scratch.row == null) {
        logErr("scratch.row must not be nullptr");
        return .null_ptr;
    }
    if (cfg.scratch.strip == null) {
        logErr("scratch.strip must not be nullptr");
        return .null_ptr;
    }
    if (cfg.scratch.packed_buf == null) {
        logErr("scratch.packed must not be nullptr");
        return .null_ptr;
    }
    return .ok;
}

/// Viewport and source extents must be usable (internal_cfg_extent_ok).
pub fn cfgExtentOk(cfg: *const Cfg) Err {
    if (cfg.dst.w <= 0 or cfg.dst.h <= 0) {
        logErr("viewport must have positive width and height");
        return .invalid_arg;
    }
    if (!dimOk(cfg.src.width) or !dimOk(cfg.src.height)) {
        logErr("source extent is zero or exceeds k_zoom_dim_max");
        return .invalid_arg;
    }
    return .ok;
}

/// Scratch buffers must hold one composited strip at the viewport width
/// (internal_cfg_scratch_ok); writes back the strip row count.
pub fn cfgScratchOk(cfg: *const Cfg, out_strip_rows: *u16) Err {
    const width: u32 = @intCast(cfg.dst.w);
    if (cfg.scratch.row_cap < width or cfg.scratch.strip_cap < width) {
        logErr("scratch row/strip buffer is narrower than the viewport");
        return .no_mem;
    }
    var rows: u32 = cfg.scratch.strip_cap / width;
    if (rows > strip_rows_max) {
        rows = strip_rows_max;
    }
    if (rows > @as(u32, @intCast(cfg.dst.h))) {
        rows = @intCast(cfg.dst.h);
    }
    const packed_need = (@as(u64, width) * @as(u64, rows) + 1) / 2;
    if (@as(u64, cfg.scratch.packed_cap) < packed_need) {
        logErr("scratch packed buffer cannot hold one dithered strip");
        return .no_mem;
    }
    out_strip_rows.* = @intCast(rows);
    return .ok;
}

/// The scale ladder: zero-valued config entries lift to the defaults, then
/// the pair must sit inside the engine ladder (internal_cfg_ladder_ok).
pub fn cfgLadderOk(cfg: *const Cfg, out_scale: *u8, out_ceiling: *u8) Err {
    const ladder_max: u8 = @intCast(scale_max);
    const ladder_min: u8 = @intCast(scale_min);
    const ceiling: u8 = if (cfg.scale_max == 0) ladder_max else cfg.scale_max;
    const opening: u8 = if (cfg.scale == 0) ladder_min else cfg.scale;
    if (ceiling > ladder_max) {
        logErr("scale_max is outside the engine ladder");
        return .invalid_arg;
    }
    if (opening > ceiling) {
        logErr("opening scale is outside the configured ladder");
        return .invalid_arg;
    }
    out_scale.* = opening;
    out_ceiling.* = ceiling;
    return .ok;
}

/// Bind a full-resolution source descriptor (zoom_source_init): the reader
/// seam, its context, and an extent inside the engine cap.
pub fn sourceInit(out: ?*Source, read: ReadFn, ctx: ?*anyopaque, width: u32, height: u32) Err {
    if (out == null) {
        logErr("source out must not be nullptr");
        return .null_ptr;
    }
    if (read == null) {
        logErr("source read seam must not be nullptr");
        return .null_ptr;
    }
    if (!dimOk(width) or !dimOk(height)) {
        logErr("source extent is zero or exceeds k_zoom_dim_max");
        return .invalid_arg;
    }
    out.?.read = read;
    out.?.ctx = ctx;
    out.?.width = width;
    out.?.height = height;
    return .ok;
}

/// Default input-silence settle window (k_zoom_settle_ms_default).
pub const settle_ms_default: u16 = 350;

/// The full open gate: pointers, extents, scratch capacity, ladder
/// (internal_cfg_ok), in the C module's order.
fn cfgOk(cfg: *const Cfg, out_strip_rows: *u16, out_scale: *u8, out_ceiling: *u8) Err {
    const e1 = cfgPtrsOk(cfg);
    if (e1 != .ok) return e1;
    const e2 = cfgExtentOk(cfg);
    if (e2 != .ok) return e2;
    const e3 = cfgScratchOk(cfg, out_strip_rows);
    if (e3 != .ok) return e3;
    return cfgLadderOk(cfg, out_scale, out_ceiling);
}

/// Copy a validated config into a live view and arm its first flush
/// (internal_view_adopt): anchors open centred on the focus point.
fn viewAdopt(v: *View, cfg: *const Cfg, opening: u8, ceiling: u8, strip_rows: u16) void {
    v.src = cfg.src;
    v.scratch = cfg.scratch;
    v.dst = cfg.dst;
    v.scale = opening;
    v.scale_max = ceiling;
    v.tone = cfg.tone;
    v.policy = cfg.policy;
    v.settle_ms = if (cfg.settle_ms == 0) settle_ms_default else cfg.settle_ms;
    v.strip_rows = strip_rows;
    const ax64 = @as(i64, cfg.focus_x) * @as(i64, opening) - @divTrunc(@as(i64, cfg.dst.w), 2);
    const ay64 = @as(i64, cfg.focus_y) * @as(i64, opening) - @divTrunc(@as(i64, cfg.dst.h), 2);
    v.anchor_x = @intCast(std.math.clamp(ax64, @as(i64, std.math.minInt(i32)), @as(i64, std.math.maxInt(i32))));
    v.anchor_y = @intCast(std.math.clamp(ay64, @as(i64, std.math.minInt(i32)), @as(i64, std.math.maxInt(i32))));
    v.last_input_ms = 0;
    v.settle_armed = false;
    v.pending = true;
    v.pending_kind = .quality;
    v.active = true;
    reclamp(v);
}

/// Open a view from a validated config (zoom_view_open).
pub fn viewOpen(v: ?*View, cfg: ?*const Cfg) Err {
    if (v == null) {
        logErr("view must not be nullptr");
        return .null_ptr;
    }
    if (cfg == null) {
        logErr("cfg must not be nullptr");
        return .null_ptr;
    }
    v.?.active = false;
    var strip_rows: u16 = 0;
    var opening: u8 = 0;
    var ceiling: u8 = 0;
    const e = cfgOk(cfg.?, &strip_rows, &opening, &ceiling);
    if (e != .ok) return e;
    viewAdopt(v.?, cfg.?, opening, ceiling, strip_rows);
    return .ok;
}

/// Swap the bound source under a live view (zoom_view_rebind): the geometry
/// re-clamps to the new extent and the input timer restarts.
pub fn viewRebind(v: ?*View, src: ?*const Source, now_ms: u32) Err {
    if (v == null) {
        logErr("view must not be nullptr");
        return .null_ptr;
    }
    if (src == null) {
        logErr("src must not be nullptr");
        return .null_ptr;
    }
    if (src.?.read == null) {
        logErr("source read seam must not be nullptr");
        return .null_ptr;
    }
    if (!v.?.active) {
        logErr("rebind on a closed view");
        return .invalid_state;
    }
    if (!dimOk(src.?.width) or !dimOk(src.?.height)) {
        logErr("source extent is zero or exceeds k_zoom_dim_max");
        return .invalid_arg;
    }
    v.?.src = src.?.*;
    reclamp(v.?);
    touch(v.?, now_ms);
    return .ok;
}

/// Mark the view owed a fresh flush (zoom_view_invalidate).
pub fn viewInvalidate(v: ?*View, now_ms: u32) Err {
    if (v == null) {
        logErr("view must not be nullptr");
        return .null_ptr;
    }
    if (!v.?.active) {
        logErr("invalidate on a closed view");
        return .invalid_state;
    }
    touch(v.?, now_ms);
    return .ok;
}

/// Pan direction (zoom_pan_t); none is the zero value and names no movement.
pub const Pan = enum(u8) { none = 0, left = 1, right = 2, up = 3, down = 4 };

/// (zoom_scale_cycle): zero-valued min lifts to the engine floor.
pub fn scaleCycle(scale: u8, min: u8, max: u8) u8 {
    const ladder_min: u8 = @intCast(scale_min);
    const floor_v: u8 = if (min == 0) ladder_min else min;
    const ceiling_v: u8 = if (max < floor_v) floor_v else max;
    if (scale >= ceiling_v) {
        return floor_v;
    }
    const doubled: u16 = @as(u16, scale) * @as(u16, 2);
    if (doubled >= ceiling_v) {
        return ceiling_v;
    }
    if (doubled < floor_v) {
        return floor_v;
    }
    return @intCast(doubled);
}

/// Change the magnification keeping the plane point under the focus fixed
/// (zoom_view_set_scale): the anchor moves by the rescale, then re-clamps.
pub fn viewSetScale(v: ?*View, scale: u8, focus_x: i32, focus_y: i32, now_ms: u32) Err {
    if (v == null) {
        logErr("view must not be nullptr");
        return .null_ptr;
    }
    if (!v.?.active) {
        logErr("set_scale on a closed view");
        return .invalid_state;
    }
    if (scale < @as(u8, @intCast(scale_min)) or scale > v.?.scale_max) {
        logErr("requested scale is off the ladder");
        return .out_of_range;
    }
    if (scale == v.?.scale) {
        return .ok;
    }
    const off_x: i64 = @as(i64, focus_x) - @as(i64, v.?.dst.x);
    const off_y: i64 = @as(i64, focus_y) - @as(i64, v.?.dst.y);
    const old: i64 = v.?.scale;
    if (old <= 0) return .invalid_state;
    const plane_x: i64 = (@as(i64, v.?.anchor_x) + off_x) * @as(i64, scale);
    const plane_y: i64 = (@as(i64, v.?.anchor_y) + off_y) * @as(i64, scale);
    const scaled_x: i64 = @divTrunc(plane_x, old) - off_x;
    const scaled_y: i64 = @divTrunc(plane_y, old) - off_y;
    v.?.anchor_x = @intCast(std.math.clamp(scaled_x, @as(i64, std.math.minInt(i32)), @as(i64, std.math.maxInt(i32))));
    v.?.anchor_y = @intCast(std.math.clamp(scaled_y, @as(i64, std.math.minInt(i32)), @as(i64, std.math.maxInt(i32))));
    v.?.scale = scale;
    reclamp(v.?);
    touch(v.?, now_ms);
    return .ok;
}

/// Move the viewport by a caller delta (zoom_view_pan): a pan that clamps to
/// no movement owes the panel nothing.
pub fn viewPan(v: ?*View, dx: i32, dy: i32, now_ms: u32) Err {
    if (v == null) {
        logErr("view must not be nullptr");
        return .null_ptr;
    }
    if (!v.?.active) {
        logErr("pan on a closed view");
        return .invalid_state;
    }
    const was_x: i32 = v.?.anchor_x;
    const was_y: i32 = v.?.anchor_y;
    v.?.anchor_x = satAdd(v.?.anchor_x, dx);
    v.?.anchor_y = satAdd(v.?.anchor_y, dy);
    reclamp(v.?);
    if ((v.?.anchor_x != was_x) or (v.?.anchor_y != was_y)) {
        touch(v.?, now_ms);
    }
    return .ok;
}

/// Pan one viewport step toward a direction (zoom_view_pan_dir): each step
/// advances by the fraction of the viewport that is NOT retained as overlap.
pub fn viewPanDir(v: ?*View, dir: Pan, now_ms: u32) Err {
    if (v == null) {
        logErr("view must not be nullptr");
        return .null_ptr;
    }
    if (!v.?.active) {
        logErr("pan_dir on a closed view");
        return .invalid_state;
    }
    const step_x: i32 = v.?.dst.w - @divTrunc(v.?.dst.w, overlap_div);
    const step_y: i32 = v.?.dst.h - @divTrunc(v.?.dst.h, overlap_div);
    var dx: i32 = 0;
    var dy: i32 = 0;
    switch (dir) {
        .left => dx = -step_x,
        .right => dx = step_x,
        .up => dy = -step_y,
        .down => dy = step_y,
        .none => {},
    }
    return viewPan(v, dx, dy, now_ms);
}

/// The refresh decision a panel consumes (zoom_present_t).
pub const Present = extern struct {
    rect: Rect = .{},
    refresh: Refresh = .fast,
    present: bool = false,
};

/// Source-space window the viewport samples (zoom_view_window).
pub fn viewWindow(v: ?*const View, out: ?*Rect) Err {
    if (v == null) {
        logErr("view must not be nullptr");
        return .null_ptr;
    }
    if (out == null) {
        logErr("out rect must not be nullptr");
        return .null_ptr;
    }
    if (!v.?.active) {
        logErr("window query on a closed view");
        return .invalid_state;
    }
    const ax = axis(v.?.anchor_x, v.?.dst.w, @intCast(v.?.scale), @intCast(v.?.src.width));
    const ay = axis(v.?.anchor_y, v.?.dst.h, @intCast(v.?.scale), @intCast(v.?.src.height));
    out.?.x = @intCast(ax.s0);
    out.?.w = @intCast(ax.count);
    out.?.y = @intCast(ay.s0);
    out.?.h = @intCast(ay.count);
    return .ok;
}

/// Settle tick (zoom_view_tick): only an open view with an armed settle
/// promotes to quality; the millisecond difference is unsigned, so a
/// wrapping counter settles early rather than late.
pub fn viewTick(v: ?*View, now_ms: u32) bool {
    if (v == null) {
        return false;
    }
    if (!v.?.active or !v.?.settle_armed) {
        return false;
    }
    if (now_ms -% v.?.last_input_ms < v.?.settle_ms) {
        return false;
    }
    v.?.settle_armed = false;
    v.?.pending = true;
    v.?.pending_kind = .quality;
    return true;
}

/// Hand the refresh decision to the panel and clear the pending flag
/// (zoom_view_present).
pub fn viewPresent(v: ?*View, out: ?*Present) Err {
    if (v == null) {
        logErr("view must not be nullptr");
        return .null_ptr;
    }
    if (out == null) {
        logErr("present out must not be nullptr");
        return .null_ptr;
    }
    if (!v.?.active) {
        logErr("present on a closed view");
        return .invalid_state;
    }
    out.?.rect = v.?.dst;
    out.?.refresh = v.?.pending_kind;
    out.?.present = v.?.pending;
    v.?.pending = false;
    return .ok;
}

const test_sut = @This();

fn testRead(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: [*]u8, out_stride: u32) callconv(.c) Err {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = out;
    _ = out_stride;
    return .ok;
}

test "axis clips the plane to the viewport and names the source span" {
    const a = test_sut.axis(0, 32, 4, 16);
    try std.testing.expectEqual(@as(i32, 0), a.d0);
    try std.testing.expectEqual(@as(i32, 32), a.d1);
    try std.testing.expectEqual(@as(u32, 0), a.s0);
    try std.testing.expectEqual(@as(u32, 8), a.count);
}

test "axis past the right edge clamps to a zero-count window" {
    const a = test_sut.axis(64, 32, 4, 16);
    try std.testing.expectEqual(@as(u32, 0), a.count);
}

test "axis on a mid-page anchor keeps the overlap window" {
    const a = test_sut.axis(32, 32, 4, 16);
    try std.testing.expectEqual(@as(i32, 0), a.d0);
    try std.testing.expectEqual(@as(i32, 32), a.d1);
    try std.testing.expectEqual(@as(u32, 8), a.s0);
    try std.testing.expectEqual(@as(u32, 8), a.count);
}

test "dimOk bounds" {
    try std.testing.expect(!test_sut.dimOk(0));
    try std.testing.expect(test_sut.dimOk(1));
    try std.testing.expect(test_sut.dimOk(test_sut.dim_max));
    try std.testing.expect(!test_sut.dimOk(test_sut.dim_max + 1));
}

test "satAdd clamps at the int32 boundary instead of wrapping" {
    try std.testing.expectEqual(@as(i32, 3), test_sut.satAdd(1, 2));
    try std.testing.expectEqual(std.math.maxInt(i32), test_sut.satAdd(std.math.maxInt(i32), 1));
    try std.testing.expectEqual(std.math.minInt(i32), test_sut.satAdd(std.math.minInt(i32), -1));
}

test "clampAnchor centres a small image and bounds a big one" {
    try std.testing.expectEqual(@as(i32, -4), test_sut.clampAnchor(0, 24, 32));
    try std.testing.expectEqual(@as(i32, 0), test_sut.clampAnchor(-9, 64, 32));
    try std.testing.expectEqual(@as(i32, 32), test_sut.clampAnchor(99, 64, 32));
    try std.testing.expectEqual(@as(i32, 10), test_sut.clampAnchor(10, 64, 32));
}

test "reclamp bounds a big image and centres a small one" {
    var v = View{ .src = .{ .width = 16, .height = 16 }, .dst = .{ .w = 32, .h = 32 }, .scale = 4 };
    v.anchor_x = 99;
    v.anchor_y = -9;
    test_sut.reclamp(&v);
    try std.testing.expectEqual(@as(i32, 32), v.anchor_x);
    try std.testing.expectEqual(@as(i32, 0), v.anchor_y);
    var s = View{ .src = .{ .width = 8, .height = 8 }, .dst = .{ .w = 32, .h = 32 }, .scale = 2 };
    s.anchor_x = 5;
    s.anchor_y = 5;
    test_sut.reclamp(&s);
    try std.testing.expectEqual(@as(i32, -8), s.anchor_x);
    try std.testing.expectEqual(@as(i32, -8), s.anchor_y);
}

test "touch under responsive arms settle and owes fast" {
    var v = View{ .policy = .responsive };
    test_sut.touch(&v, 1000);
    try std.testing.expectEqual(@as(u32, 1000), v.last_input_ms);
    try std.testing.expect(v.pending);
    try std.testing.expectEqual(Refresh.fast, v.pending_kind);
    try std.testing.expect(v.settle_armed);
}

test "touch under quality owes a full flush and arms nothing" {
    var v = View{ .policy = .quality };
    test_sut.touch(&v, 1000);
    try std.testing.expect(v.pending);
    try std.testing.expectEqual(Refresh.quality, v.pending_kind);
    try std.testing.expect(!v.settle_armed);
}

test "close drops everything the view owes" {
    var v = View{ .active = true, .pending = true, .settle_armed = true };
    try std.testing.expect(test_sut.isActive(&v));
    test_sut.close(&v);
    try std.testing.expect(!test_sut.isActive(&v));
    try std.testing.expect(!v.pending);
    try std.testing.expect(!v.settle_armed);
}

test "cfgPtrsOk rejects each missing pointer" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 16, .height = 16 }, .dst = .{ .w = 32, .h = 24 } };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 16 };
    try std.testing.expectEqual(Err.ok, test_sut.cfgPtrsOk(&cfg));
    cfg.src.read = null;
    try std.testing.expectEqual(Err.null_ptr, test_sut.cfgPtrsOk(&cfg));
    cfg.src.read = testRead;
    cfg.scratch.row = null;
    try std.testing.expectEqual(Err.null_ptr, test_sut.cfgPtrsOk(&cfg));
}

test "cfgExtentOk checks viewport and source extents" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 24 } };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 16 };
    try std.testing.expectEqual(Err.ok, test_sut.cfgExtentOk(&cfg));
    cfg.dst.w = 0;
    try std.testing.expectEqual(Err.invalid_arg, test_sut.cfgExtentOk(&cfg));
    cfg.dst.w = 32;
    cfg.src.width = test_sut.dim_max + 1;
    try std.testing.expectEqual(Err.invalid_arg, test_sut.cfgExtentOk(&cfg));
}

test "cfgScratchOk derives strip rows and caps the packed need" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 2 } };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 64, .packed_cap = 33 };
    var rows: u16 = 0;
    try std.testing.expectEqual(Err.ok, test_sut.cfgScratchOk(&cfg, &rows));
    try std.testing.expectEqual(@as(u16, 2), rows);
    cfg.dst.h = 40;
    cfg.scratch.strip_cap = 32 * 40;
    cfg.scratch.packed_cap = 512;
    try std.testing.expectEqual(Err.ok, test_sut.cfgScratchOk(&cfg, &rows));
    try std.testing.expectEqual(@as(u16, 32), rows);
    cfg.scratch.row_cap = 31;
    try std.testing.expectEqual(Err.no_mem, test_sut.cfgScratchOk(&cfg, &rows));
    cfg.scratch.row_cap = 32;
    cfg.scratch.packed_cap = 511;
    try std.testing.expectEqual(Err.no_mem, test_sut.cfgScratchOk(&cfg, &rows));
}

test "cfgLadderOk lifts zero defaults and bounds the ladder" {
    var cfg = Cfg{ .src = .{ .read = undefined, .width = 16, .height = 16 }, .dst = .{ .w = 32, .h = 24 } };
    var opening: u8 = 0;
    var ceiling: u8 = 0;
    cfg.scale = 0;
    cfg.scale_max = 0;
    try std.testing.expectEqual(Err.ok, test_sut.cfgLadderOk(&cfg, &opening, &ceiling));
    try std.testing.expectEqual(@as(u8, 1), opening);
    try std.testing.expectEqual(@as(u8, 8), ceiling);
    cfg.scale = 3;
    cfg.scale_max = 4;
    try std.testing.expectEqual(Err.ok, test_sut.cfgLadderOk(&cfg, &opening, &ceiling));
    try std.testing.expectEqual(@as(u8, 3), opening);
    try std.testing.expectEqual(@as(u8, 4), ceiling);
    cfg.scale_max = 9;
    try std.testing.expectEqual(Err.invalid_arg, test_sut.cfgLadderOk(&cfg, &opening, &ceiling));
    cfg.scale_max = 4;
    cfg.scale = 5;
    try std.testing.expectEqual(Err.invalid_arg, test_sut.cfgLadderOk(&cfg, &opening, &ceiling));
}

test "sourceInit binds reader, context and extent" {
    var src = Source{};
    try std.testing.expectEqual(Err.ok, test_sut.sourceInit(&src, testRead, null, 800, 600));
    try std.testing.expectEqual(@as(u32, 800), src.width);
    try std.testing.expectEqual(@as(u32, 600), src.height);
    try std.testing.expectEqual(Err.null_ptr, test_sut.sourceInit(null, testRead, null, 8, 8));
    try std.testing.expectEqual(Err.null_ptr, test_sut.sourceInit(&src, null, null, 8, 8));
    try std.testing.expectEqual(Err.invalid_arg, test_sut.sourceInit(&src, testRead, null, 0, 8));
}

test "log hook receives rejected-config messages" {
    const Hook = struct {
        var hits_g: usize = 0;
        fn f(_: []const u8) void {
            hits_g += 1;
        }
    };
    Hook.hits_g = 0;
    test_sut.log_hook = Hook.f;
    defer test_sut.log_hook = null;
    var cfg = Cfg{ .src = .{ .width = 16, .height = 16 }, .dst = .{ .w = 32, .h = 24 } };
    cfg.scratch = .{ .row_cap = 32, .strip_cap = 32, .packed_cap = 16 };
    try std.testing.expectEqual(Err.null_ptr, test_sut.cfgPtrsOk(&cfg));
    try std.testing.expectEqual(@as(usize, 1), Hook.hits_g);
}

test "viewOpen adopts a valid config" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 24 }, .focus_x = 10, .focus_y = 8, .scale = 2, .scale_max = 4 };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 24 };
    var v = View{};
    try std.testing.expectEqual(Err.ok, test_sut.viewOpen(&v, &cfg));
    try std.testing.expect(v.active);
    try std.testing.expectEqual(@as(u8, 2), v.scale);
    try std.testing.expectEqual(@as(u8, 4), v.scale_max);
    try std.testing.expectEqual(@as(u16, 350), v.settle_ms);
    try std.testing.expect(v.pending);
    try std.testing.expectEqual(@as(i32, 4), v.anchor_x);
    try std.testing.expectEqual(@as(i32, 4), v.anchor_y);
    var closed = View{};
    cfg.dst.w = 0;
    try std.testing.expectEqual(Err.invalid_arg, test_sut.viewOpen(&closed, &cfg));
    try std.testing.expect(!closed.active);
}

test "viewRebind guards state and re-clamps to the new source" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 24 } };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 16 };
    var v = View{};
    try std.testing.expectEqual(Err.ok, test_sut.viewOpen(&v, &cfg));
    var src2 = Source{ .read = testRead, .width = 100, .height = 100 };
    try std.testing.expectEqual(Err.ok, test_sut.viewRebind(&v, &src2, 500));
    try std.testing.expectEqual(@as(u32, 100), v.src.width);
    var closed = View{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.viewRebind(&closed, &src2, 10));
    try std.testing.expectEqual(Err.invalid_state, test_sut.viewInvalidate(&closed, 10));
    try std.testing.expectEqual(Err.ok, test_sut.viewInvalidate(&v, 900));
}

test "scaleCycle doubles and wraps" {
    try std.testing.expectEqual(@as(u8, 2), test_sut.scaleCycle(1, 1, 8));
    try std.testing.expectEqual(@as(u8, 8), test_sut.scaleCycle(4, 1, 8));
    try std.testing.expectEqual(@as(u8, 1), test_sut.scaleCycle(8, 1, 8));
    try std.testing.expectEqual(@as(u8, 4), test_sut.scaleCycle(2, 2, 4));
    try std.testing.expectEqual(@as(u8, 8), test_sut.scaleCycle(5, 1, 8));
    try std.testing.expectEqual(@as(u8, 3), test_sut.scaleCycle(1, 3, 8));
}

test "viewSetScale keeps the focus plane point fixed" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 24 }, .focus_x = 10, .focus_y = 8, .scale = 2, .scale_max = 4 };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 24 };
    var v = View{};
    try std.testing.expectEqual(Err.ok, test_sut.viewOpen(&v, &cfg));
    try std.testing.expectEqual(Err.ok, test_sut.viewSetScale(&v, 4, 16, 12, 100));
    try std.testing.expectEqual(@as(u8, 4), v.scale);
    try std.testing.expectEqual(@as(i32, 24), v.anchor_x);
    try std.testing.expectEqual(@as(i32, 20), v.anchor_y);
    try std.testing.expectEqual(Err.ok, test_sut.viewSetScale(&v, 4, 16, 12, 200));
    try std.testing.expectEqual(Err.out_of_range, test_sut.viewSetScale(&v, 5, 0, 0, 300));
    var closed = View{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.viewSetScale(&closed, 2, 0, 0, 0));
}

test "viewPan touches only when it moves" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 24 } };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 16 };
    var v = View{};
    try std.testing.expectEqual(Err.ok, test_sut.viewOpen(&v, &cfg));
    try std.testing.expectEqual(Err.ok, test_sut.viewPan(&v, 4, 0, 100));
    try std.testing.expectEqual(@as(i32, 4), v.anchor_x);
    try std.testing.expect(v.pending);
    v.pending = false;
    try std.testing.expectEqual(Err.ok, test_sut.viewPan(&v, 0, 0, 200));
    try std.testing.expect(!v.pending);
    try std.testing.expectEqual(Err.ok, test_sut.viewPanDir(&v, .right, 300));
    try std.testing.expectEqual(@as(i32, 32), v.anchor_x);
    var closed = View{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.viewPan(&closed, 1, 0, 0));
    try std.testing.expectEqual(Err.invalid_state, test_sut.viewPanDir(&closed, .up, 0));
}

test "viewWindow names the clipped source span" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 24 } };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 16 };
    var v = View{};
    try std.testing.expectEqual(Err.ok, test_sut.viewOpen(&v, &cfg));
    var win = Rect{};
    try std.testing.expectEqual(Err.ok, test_sut.viewWindow(&v, &win));
    try std.testing.expectEqual(@as(i32, 0), win.x);
    try std.testing.expectEqual(@as(i32, 0), win.y);
    try std.testing.expect(win.w > 0 and win.w <= 640);
    try std.testing.expect(win.h > 0 and win.h <= 480);
    var closed = View{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.viewWindow(&closed, &win));
    try std.testing.expectEqual(Err.null_ptr, test_sut.viewWindow(&v, null));
}

test "viewTick promotes to quality after the settle window" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 24 } };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 16 };
    var v = View{};
    try std.testing.expectEqual(Err.ok, test_sut.viewOpen(&v, &cfg));
    try std.testing.expectEqual(Err.ok, test_sut.viewPan(&v, 4, 0, 100));
    try std.testing.expect(!test_sut.viewTick(&v, 100));
    try std.testing.expect(!test_sut.viewTick(&v, 449));
    try std.testing.expect(test_sut.viewTick(&v, 450));
    try std.testing.expect(!v.settle_armed);
    try std.testing.expect(v.pending);
    try std.testing.expectEqual(Refresh.quality, v.pending_kind);
    try std.testing.expect(!test_sut.viewTick(&v, 500));
}

test "viewPresent clears the pending flag" {
    var buf: [64]u8 = undefined;
    var cfg = Cfg{ .src = .{ .read = testRead, .width = 640, .height = 480 }, .dst = .{ .w = 32, .h = 24 } };
    cfg.scratch = .{ .row = buf[0..].ptr, .strip = buf[0..].ptr, .packed_buf = buf[0..].ptr, .row_cap = 32, .strip_cap = 32, .packed_cap = 16 };
    var v = View{};
    try std.testing.expectEqual(Err.ok, test_sut.viewOpen(&v, &cfg));
    try std.testing.expectEqual(Err.ok, test_sut.viewPan(&v, 4, 0, 100));
    var pres = Present{};
    try std.testing.expectEqual(Err.ok, test_sut.viewPresent(&v, &pres));
    try std.testing.expect(pres.present);
    try std.testing.expectEqual(Refresh.fast, pres.refresh);
    try std.testing.expectEqual(@as(i32, 32), pres.rect.w);
    try std.testing.expect(!v.pending);
    try std.testing.expectEqual(Err.ok, test_sut.viewPresent(&v, &pres));
    try std.testing.expect(!pres.present);
    var closed = View{};
    try std.testing.expectEqual(Err.invalid_state, test_sut.viewPresent(&closed, &pres));
}

test "zoom struct layout matches test_sut.h" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(Rect));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Rect, "x"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(Rect, "y"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(Rect, "w"));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(Rect, "h"));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(Source));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Source, "read"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(Source, "ctx"));
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(Source, "width"));
    try std.testing.expectEqual(@as(usize, 20), @offsetOf(Source, "height"));
    try std.testing.expectEqual(@as(usize, 48), @sizeOf(Scratch));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Scratch, "row"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(Scratch, "row_cap"));
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(Scratch, "strip"));
    try std.testing.expectEqual(@as(usize, 24), @offsetOf(Scratch, "strip_cap"));
    try std.testing.expectEqual(@as(usize, 32), @offsetOf(Scratch, "packed_buf"));
    try std.testing.expectEqual(@as(usize, 40), @offsetOf(Scratch, "packed_cap"));
    try std.testing.expectEqual(@as(usize, 120), @sizeOf(View));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(View, "src"));
    try std.testing.expectEqual(@as(usize, 24), @offsetOf(View, "scratch"));
    try std.testing.expectEqual(@as(usize, 72), @offsetOf(View, "dst"));
    try std.testing.expectEqual(@as(usize, 88), @offsetOf(View, "anchor_x"));
    try std.testing.expectEqual(@as(usize, 92), @offsetOf(View, "anchor_y"));
    try std.testing.expectEqual(@as(usize, 96), @offsetOf(View, "last_input_ms"));
    try std.testing.expectEqual(@as(usize, 100), @offsetOf(View, "settle_ms"));
    try std.testing.expectEqual(@as(usize, 102), @offsetOf(View, "strip_rows"));
    try std.testing.expectEqual(@as(usize, 104), @offsetOf(View, "scale"));
    try std.testing.expectEqual(@as(usize, 105), @offsetOf(View, "scale_max"));
    try std.testing.expectEqual(@as(usize, 106), @offsetOf(View, "policy"));
    try std.testing.expectEqual(@as(usize, 107), @offsetOf(View, "pending_kind"));
    try std.testing.expectEqual(@as(usize, 108), @offsetOf(View, "pending"));
    try std.testing.expectEqual(@as(usize, 109), @offsetOf(View, "settle_armed"));
    try std.testing.expectEqual(@as(usize, 110), @offsetOf(View, "active"));
    try std.testing.expectEqual(@as(usize, 112), @offsetOf(View, "tone"));
    try std.testing.expectEqual(@as(usize, 112), @sizeOf(Cfg));
    try std.testing.expectEqual(@as(usize, 88), @offsetOf(Cfg, "scale"));
    try std.testing.expectEqual(@as(usize, 89), @offsetOf(Cfg, "scale_max"));
    try std.testing.expectEqual(@as(usize, 90), @offsetOf(Cfg, "policy"));
    try std.testing.expectEqual(@as(usize, 92), @offsetOf(Cfg, "settle_ms"));
    try std.testing.expectEqual(@as(usize, 96), @offsetOf(Cfg, "focus_x"));
    try std.testing.expectEqual(@as(usize, 100), @offsetOf(Cfg, "focus_y"));
    try std.testing.expectEqual(@as(usize, 104), @offsetOf(Cfg, "tone"));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(Present));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Present, "rect"));
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(Present, "refresh"));
    try std.testing.expectEqual(@as(usize, 17), @offsetOf(Present, "present"));
}
