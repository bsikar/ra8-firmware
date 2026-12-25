//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure decision logic for the GLCDC/LCD backend of the display PAL: what a
//! caller's `display_cfg_t` has to satisfy, the geometry the backend snapshots
//! out of it, the bounds a flushed rectangle has to respect, and the spans a
//! cache clean has to cover. Nothing here touches MMIO, the GLCDC HAL or the
//! board; `../ra8_display_pal_lcd_abi.zig` owns the bring-up sequence, the
//! vtable and the barrier.

const std = @import("std");

/// The backend-agnostic half's types and error codes, re-exported so a module
/// that imports this file reaches them through one import.
pub const core = @import("root.zig");

/// Numeric constants of the LCD bring-up, `ra8_display_pal_lcd_const_t` and
/// `disp_lcd_mask_t` in the C.
pub const lcd = struct {
    /// Pin/clock settle after `ra8_board_glcdc_init`, in milliseconds.
    pub const settle_ms: u32 = 200;
    /// 24-bit ARGB written to the BG plane.
    pub const bg_color_black: u32 = 0;
    /// AXI burst alignment the framebuffer is expected to honour (HUM Ch 63).
    pub const fb_align_bytes: u32 = 64;
    /// Bytes per RGB565 pixel.
    pub const rgb565_bpp: u32 = 2;
    /// RGB565 pixel mask applied to `display_clear`'s 32-bit colour.
    pub const rgb565_mask: u32 = 0xFFFF;
};

/// `lcd_ctx_t`: the backend's private context, reached through the PAL
/// handle's opaque `ctx` pointer. Carries the caps and framebuffer snapshots
/// so `get_caps` and `get_framebuffer` stay O(1) reads.
pub const Ctx = extern struct {
    caps: core.Caps = .{},
    fb: core.Fb = .{},
    started: bool = false,
};

/// One packed RGB565 row.
pub fn strideBytes(width_px: u16) u32 {
    return @as(u32, width_px) * lcd.rgb565_bpp;
}

/// The smallest framebuffer this geometry can be painted into. Widened to 64
/// bits on purpose: the C computed this in `uint32_t`, so a geometry needing
/// more than 4 GiB wrapped to a small figure and could be *accepted*. No
/// `uint32_t` byte count can satisfy such a geometry, so computing it wide
/// rejects it instead.
pub fn neededBytes(width_px: u16, height_px: u16) u64 {
    return @as(u64, strideBytes(width_px)) * @as(u64, height_px);
}

/// `internal_lcd_validate_cfg`, in the C's order: the framebuffer pointer
/// first, then the dimensions, then the pixel format, then the panel timing,
/// then the buffer size. The order is the contract, because a caller with two
/// faults sees the first one named.
pub fn validateCfg(cfg: core.CfgView) u16 {
    if (!cfg.has_framebuffer) return core.err_null_ptr;
    if (cfg.width_px == 0 or cfg.height_px == 0) return core.err_invalid_arg;
    if (cfg.pixfmt != core.pixfmt_rgb565) return core.err_not_supported;
    // The GLCDC path needs the panel's RGB timing; the board BSP supplies it.
    // Host and e-ink backends leave it null, which is why it is checked here
    // and not in the dispatcher.
    if (!cfg.has_panel_timing) return core.err_invalid_arg;
    if (@as(u64, cfg.framebuffer_bytes) < neededBytes(cfg.width_px, cfg.height_px)) {
        return core.err_invalid_arg;
    }
    return core.err_ok;
}

/// The caps half of `internal_lcd_snapshot`. An LCD scans continuously and
/// answers a partial update, and its refresh latency is not a figure this
/// backend reports.
pub fn capsFor(width_px: u16, height_px: u16) core.Caps {
    return .{
        .width_px = width_px,
        .height_px = height_px,
        .pixfmt = core.pixfmt_rgb565,
        .stride_bytes = strideBytes(width_px),
        .refresh_latency_us_typ = 0,
        .supports_partial_update = true,
        .continuous_refresh = true,
    };
}

/// The framebuffer half of `internal_lcd_snapshot`: the caller's own buffer,
/// described back to it.
pub fn fbFor(pixels: ?*anyopaque, width_px: u16, height_px: u16) core.Fb {
    return .{
        .pixels = pixels,
        .width_px = width_px,
        .height_px = height_px,
        .stride_bytes = strideBytes(width_px),
        .pixfmt = core.pixfmt_rgb565,
    };
}

/// `internal_lcd_check_rect`: four sequential checks rather than one compound
/// boolean, so each way out of the decision is reachable on its own. The two
/// sums are 32-bit, so a rectangle that would overflow `u16` is rejected
/// rather than wrapping into range.
pub fn checkRect(caps: core.Caps, r: core.Rect) u16 {
    if (r.x > caps.width_px) return core.err_invalid_arg;
    if (r.y > caps.height_px) return core.err_invalid_arg;
    if (@as(u32, r.x) + @as(u32, r.w) > @as(u32, caps.width_px)) return core.err_invalid_arg;
    if (@as(u32, r.y) + @as(u32, r.h) > @as(u32, caps.height_px)) return core.err_invalid_arg;
    return core.err_ok;
}

/// The pixel `display_clear` writes: the low 16 bits of the caller's colour.
pub fn rgb565Of(color: u32) u16 {
    return @truncate(color & lcd.rgb565_mask);
}

/// How many pixels a clear touches.
pub fn pixelCount(fb: core.Fb) u32 {
    return @as(u32, fb.width_px) * @as(u32, fb.height_px);
}

/// Byte offset of a flushed rectangle's first row from the framebuffer base.
pub fn rowSpanOffset(fb: core.Fb, r: core.Rect) u32 {
    return @as(u32, r.y) *| fb.stride_bytes;
}

/// Bytes a flushed rectangle's row span covers. Whole rows, never a strided
/// `w * h` slice: a superset of the rectangle, exact for the full-width
/// flushes the reader issues, and safe for a partial-width one.
pub fn rowSpanBytes(fb: core.Fb, r: core.Rect) u32 {
    return @as(u32, r.h) *| fb.stride_bytes;
}

/// Bytes the whole framebuffer covers, which is what a clear has just dirtied.
pub fn wholeFbBytes(fb: core.Fb) u32 {
    return fb.stride_bytes *| @as(u32, fb.height_px);
}

/// The framebuffer shape `internal_lcd_deinit` leaves behind: the pointer is
/// dropped so a stale descriptor cannot be painted through, and the geometry
/// is deliberately left as it was.
pub fn releasedFb(fb: core.Fb) core.Fb {
    var next = fb;
    next.pixels = null;
    return next;
}

comptime {
    // `Fb` leads with a pointer, so the caps snapshot is padded out to pointer
    // alignment ahead of it.
    std.debug.assert(@offsetOf(Ctx, "caps") == 0);
    std.debug.assert(@offsetOf(Ctx, "fb") == std.mem.alignForward(usize, @sizeOf(core.Caps), @alignOf(core.Fb)));
    std.debug.assert(@offsetOf(Ctx, "started") == @offsetOf(Ctx, "fb") + @sizeOf(core.Fb));
}

fn goodCfg() core.CfgView {
    return .{
        .has_framebuffer = true,
        .width_px = 320,
        .height_px = 240,
        .pixfmt = core.pixfmt_rgb565,
        .has_panel_timing = true,
        .framebuffer_bytes = 320 * 240 * 2,
    };
}

test "a packed RGB565 buffer of exactly the needed size is accepted" {
    try std.testing.expectEqual(core.err_ok, validateCfg(goodCfg()));
}

test "a null framebuffer is the first thing refused" {
    var cfg = goodCfg();
    cfg.has_framebuffer = false;
    // Every other field is also wrong, and the pointer still wins.
    cfg.width_px = 0;
    cfg.pixfmt = core.pixfmt_grey4;
    try std.testing.expectEqual(core.err_null_ptr, validateCfg(cfg));
}

test "a zero dimension is refused before the pixel format" {
    var cfg = goodCfg();
    cfg.width_px = 0;
    cfg.pixfmt = core.pixfmt_grey1;
    try std.testing.expectEqual(core.err_invalid_arg, validateCfg(cfg));
    cfg = goodCfg();
    cfg.height_px = 0;
    try std.testing.expectEqual(core.err_invalid_arg, validateCfg(cfg));
}

test "a non-RGB565 format is not supported rather than invalid" {
    var cfg = goodCfg();
    cfg.pixfmt = core.pixfmt_grey4;
    try std.testing.expectEqual(core.err_not_supported, validateCfg(cfg));
    cfg.pixfmt = core.pixfmt_rgb888;
    try std.testing.expectEqual(core.err_not_supported, validateCfg(cfg));
}

test "a missing panel timing is refused, and after the format check" {
    var cfg = goodCfg();
    cfg.has_panel_timing = false;
    try std.testing.expectEqual(core.err_invalid_arg, validateCfg(cfg));
    // A grey4 buffer with no timing is still reported as the format problem.
    cfg.pixfmt = core.pixfmt_grey4;
    try std.testing.expectEqual(core.err_not_supported, validateCfg(cfg));
}

test "a geometry too large for any u32 byte count is refused, not wrapped" {
    var cfg = goodCfg();
    cfg.width_px = 65535;
    cfg.height_px = 65535;
    cfg.framebuffer_bytes = 0xFFFF_FFFF;
    try std.testing.expectEqual(core.err_invalid_arg, validateCfg(cfg));
}

test "a buffer one byte short of the geometry is refused" {
    var cfg = goodCfg();
    cfg.framebuffer_bytes = (320 * 240 * 2) - 1;
    try std.testing.expectEqual(core.err_invalid_arg, validateCfg(cfg));
    cfg.framebuffer_bytes = (320 * 240 * 2) + 4096;
    try std.testing.expectEqual(core.err_ok, validateCfg(cfg));
}

test "stride is one packed RGB565 row and needed bytes is the whole buffer" {
    try std.testing.expectEqual(@as(u32, 640), strideBytes(320));
    try std.testing.expectEqual(@as(u32, 0), strideBytes(0));
    try std.testing.expectEqual(@as(u64, 640 * 240), neededBytes(320, 240));
    // Computed wide, so the largest geometry expressible does not wrap into a
    // figure some u32 byte count could satisfy.
    try std.testing.expectEqual(@as(u64, 65535) * 2 * 65535, neededBytes(65535, 65535));
}

test "caps report a continuously refreshed RGB565 panel with partial update" {
    const caps = capsFor(1024, 600);
    try std.testing.expectEqual(@as(u16, 1024), caps.width_px);
    try std.testing.expectEqual(@as(u16, 600), caps.height_px);
    try std.testing.expectEqual(core.pixfmt_rgb565, caps.pixfmt);
    try std.testing.expectEqual(@as(u32, 2048), caps.stride_bytes);
    try std.testing.expectEqual(@as(u32, 0), caps.refresh_latency_us_typ);
    try std.testing.expect(caps.supports_partial_update);
    try std.testing.expect(caps.continuous_refresh);
}

test "the framebuffer snapshot describes the caller's own buffer" {
    var storage: [16]u16 = @splat(0);
    const fb = fbFor(&storage, 4, 2);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&storage)), fb.pixels);
    try std.testing.expectEqual(@as(u32, 8), fb.stride_bytes);
    try std.testing.expectEqual(core.pixfmt_rgb565, fb.pixfmt);
    try std.testing.expectEqual(@as(u32, 8), pixelCount(fb));
}

test "a rectangle filling the panel fits, and one pixel past it does not" {
    const caps = capsFor(320, 240);
    try std.testing.expectEqual(core.err_ok, checkRect(caps, .{ .x = 0, .y = 0, .w = 320, .h = 240 }));
    try std.testing.expectEqual(core.err_ok, checkRect(caps, .{ .x = 319, .y = 239, .w = 1, .h = 1 }));
    try std.testing.expectEqual(
        core.err_invalid_arg,
        checkRect(caps, .{ .x = 0, .y = 0, .w = 321, .h = 240 }),
    );
    try std.testing.expectEqual(
        core.err_invalid_arg,
        checkRect(caps, .{ .x = 0, .y = 0, .w = 320, .h = 241 }),
    );
}

test "an origin on the far edge is allowed only with an empty extent" {
    const caps = capsFor(320, 240);
    // x == width is not itself out of range: the C compares with >.
    try std.testing.expectEqual(core.err_ok, checkRect(caps, .{ .x = 320, .y = 240, .w = 0, .h = 0 }));
    try std.testing.expectEqual(
        core.err_invalid_arg,
        checkRect(caps, .{ .x = 321, .y = 0, .w = 0, .h = 0 }),
    );
    try std.testing.expectEqual(
        core.err_invalid_arg,
        checkRect(caps, .{ .x = 0, .y = 241, .w = 0, .h = 0 }),
    );
}

test "a rectangle whose sum would overflow u16 is refused, not wrapped" {
    const caps = capsFor(320, 240);
    try std.testing.expectEqual(
        core.err_invalid_arg,
        checkRect(caps, .{ .x = 300, .y = 0, .w = 65535, .h = 0 }),
    );
    try std.testing.expectEqual(
        core.err_invalid_arg,
        checkRect(caps, .{ .x = 0, .y = 200, .w = 0, .h = 65535 }),
    );
}

test "an empty rectangle is accepted anywhere inside the panel" {
    const caps = capsFor(320, 240);
    try std.testing.expectEqual(core.err_ok, checkRect(caps, .{}));
    try std.testing.expectEqual(core.err_ok, checkRect(caps, .{ .x = 160, .y = 120, .w = 0, .h = 0 }));
}

test "clear keeps only the low sixteen bits of the colour" {
    try std.testing.expectEqual(@as(u16, 0xF800), rgb565Of(0xF800));
    try std.testing.expectEqual(@as(u16, 0xFFFF), rgb565Of(0xFFFF_FFFF));
    try std.testing.expectEqual(@as(u16, 0x0000), rgb565Of(0xDEAD_0000));
    try std.testing.expectEqual(@as(u16, 0x1234), rgb565Of(0xABCD_1234));
}

test "a flush cleans whole rows, a superset of the rectangle" {
    const fb = fbFor(null, 320, 240);
    const rect: core.Rect = .{ .x = 8, .y = 10, .w = 16, .h = 4 };
    // Offset and span ignore x and w on purpose: whole rows, never a strided slice.
    try std.testing.expectEqual(@as(u32, 10 * 640), rowSpanOffset(fb, rect));
    try std.testing.expectEqual(@as(u32, 4 * 640), rowSpanBytes(fb, rect));
    const full: core.Rect = .{ .x = 0, .y = 0, .w = 320, .h = 240 };
    try std.testing.expectEqual(@as(u32, 0), rowSpanOffset(fb, full));
    try std.testing.expectEqual(wholeFbBytes(fb), rowSpanBytes(fb, full));
}

test "a clear cleans the whole contiguous framebuffer" {
    const fb = fbFor(null, 1024, 600);
    try std.testing.expectEqual(@as(u32, 2048 * 600), wholeFbBytes(fb));
    try std.testing.expectEqual(@as(u32, 1024 * 600), pixelCount(fb));
}

test "teardown drops the framebuffer pointer and keeps the geometry" {
    var storage: [4]u16 = @splat(0);
    const bound = fbFor(&storage, 2, 2);
    const released = releasedFb(bound);
    try std.testing.expectEqual(@as(?*anyopaque, null), released.pixels);
    try std.testing.expectEqual(bound.width_px, released.width_px);
    try std.testing.expectEqual(bound.height_px, released.height_px);
    try std.testing.expectEqual(bound.stride_bytes, released.stride_bytes);
    try std.testing.expectEqual(bound.pixfmt, released.pixfmt);
}

test "a zeroed context is not started and holds no buffer" {
    const ctx: Ctx = .{};
    try std.testing.expect(!ctx.started);
    try std.testing.expectEqual(@as(?*anyopaque, null), ctx.fb.pixels);
    try std.testing.expectEqual(@as(u16, 0), ctx.caps.width_px);
}

test "the bring-up constants are the ones the panel sequence documents" {
    try std.testing.expectEqual(@as(u32, 200), lcd.settle_ms);
    try std.testing.expectEqual(@as(u32, 0), lcd.bg_color_black);
    try std.testing.expectEqual(@as(u32, 64), lcd.fb_align_bytes);
    try std.testing.expectEqual(@as(u32, 2), lcd.rgb565_bpp);
    try std.testing.expectEqual(@as(u32, 0xFFFF), lcd.rgb565_mask);
}

test "lcd rowSpan and wholeFbBytes saturate on extreme u16 geometries without u32 overflow" {
    const fb = fbFor(null, std.math.maxInt(u16), std.math.maxInt(u16));
    const r = core.Rect{ .x = 0, .y = std.math.maxInt(u16), .w = 1, .h = std.math.maxInt(u16) };
    try std.testing.expectEqual(std.math.maxInt(u32), rowSpanOffset(fb, r));
    try std.testing.expectEqual(std.math.maxInt(u32), rowSpanBytes(fb, r));
    try std.testing.expectEqual(std.math.maxInt(u32), wholeFbBytes(fb));
}
