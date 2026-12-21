//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-testable half of the e-ink (IT8951) panel backend: the RGB565 to
//! greyscale conversion, the waveform mapping, the config validation order and
//! the bounded row packing. Nothing here touches the panel; the boundary in
//! `ra8_display_pal_eink.zig` owns every `ra8_epaper_*` call.

const std = @import("std");
pub const core = @import("root.zig");

/// Numeric constants for the e-ink backend.
pub const eink = struct {
    pub const rgb565_bpp: u32 = 2;
    /// Typical GC16 latency, reported through caps.
    pub const refresh_quality_us: u32 = 450_000;
    /// Widest row the bounded scratch line can hold.
    pub const line_max_px: u32 = 4096;
    /// Rec.601 weights, scaled by 256.
    pub const luma_r: u32 = 77;
    pub const luma_g: u32 = 150;
    pub const luma_b: u32 = 29;
    pub const luma_shift: u5 = 8;
    pub const nibble_shift: u3 = 4;
    pub const px_per_byte_4bpp: u32 = 2;
    pub const nibble_mask: u8 = 0x0F;
    /// 4 bpp white, used to pad an odd trailing pixel.
    pub const white_nibble: u8 = 0x0F;

    pub const r5_shift: u4 = 11;
    pub const g6_shift: u4 = 5;
    pub const r5_mask: u16 = 0x1F;
    pub const g6_mask: u16 = 0x3F;
    pub const b5_mask: u16 = 0x1F;
};

/// IT8951 waveform modes, as `ra8_epaper` numbers them.
pub const Waveform = enum(u32) {
    init = 0,
    du = 1,
    gc16 = 2,
    a2 = 3,
};

/// IT8951 pixel formats, as `ra8_epaper` numbers them.
pub const PixelFormat = enum(u32) {
    bpp1 = 0,
    bpp2 = 1,
    bpp4 = 2,
    bpp8 = 3,
};

/// Backend context attached to the PAL handle.
pub const Ctx = extern struct {
    caps: core.Caps = .{},
    fb: core.Fb = .{},
    initialised: bool = false,
};

comptime {
    // `Fb` leads with a pointer, so the caps snapshot is padded out to pointer
    // alignment ahead of it.
    std.debug.assert(@offsetOf(Ctx, "caps") == 0);
    std.debug.assert(@offsetOf(Ctx, "fb") == std.mem.alignForward(usize, @sizeOf(core.Caps), @alignOf(core.Fb)));
    std.debug.assert(@offsetOf(Ctx, "initialised") == @offsetOf(Ctx, "fb") + @sizeOf(core.Fb));
}

/// Rec.601 luma of one RGB565 pixel, 8 bits.
///
/// The 5- and 6-bit channels are expanded to 8 bits by bit replication, so 0
/// stays 0 and a saturated channel stays 255.
pub fn lumaFromRgb565(px: u16) u8 {
    const r5: u32 = (px >> eink.r5_shift) & eink.r5_mask;
    const g6: u32 = (px >> eink.g6_shift) & eink.g6_mask;
    const b5: u32 = px & eink.b5_mask;
    const r8 = (r5 << 3) | (r5 >> 2);
    const g8 = (g6 << 2) | (g6 >> 4);
    const b8 = (b5 << 3) | (b5 >> 2);
    const luma = ((r8 * eink.luma_r) + (g8 * eink.luma_g) + (b8 * eink.luma_b)) >> eink.luma_shift;
    return @truncate(luma);
}

/// Waveform for a PAL refresh hint: fast picks A2, init picks INIT, anything
/// else picks GC16.
pub fn waveformFor(hint: u8) Waveform {
    if (hint == core.refresh_fast) return .a2;
    if (hint == core.refresh_init) return .init;
    return .gc16;
}

/// One packed RGB565 row.
pub fn strideBytes(width_px: u16) u32 {
    return @as(u32, width_px) * eink.rgb565_bpp;
}

/// The smallest framebuffer this geometry can be painted into. Wide for the
/// same reason as the LCD backend: a geometry no `u32` byte count could satisfy
/// must be rejected, not wrapped into one that looks satisfiable.
pub fn neededBytes(width_px: u16, height_px: u16) u64 {
    return @as(u64, strideBytes(width_px)) * @as(u64, height_px);
}

/// Bytes a packed 4 bpp row occupies, the odd-pixel tail included.
pub fn packedRowBytes(width_px: u16) u32 {
    return (@as(u32, width_px) + eink.px_per_byte_4bpp - 1) / eink.px_per_byte_4bpp;
}

/// `internal_eink_validate_cfg`: the LCD backend's rules plus the two this
/// panel adds, the BSP-supplied IT8951 descriptor and the bounded row width.
pub fn validateCfg(cfg: core.CfgView) u16 {
    if (!cfg.has_framebuffer) return core.err_null_ptr;
    if (cfg.width_px == 0 or cfg.height_px == 0) return core.err_invalid_arg;
    if (cfg.pixfmt != core.pixfmt_rgb565) return core.err_not_supported;
    if (cfg.width_px > eink.line_max_px) return core.err_invalid_arg;
    // The IT8951 descriptor is BSP-supplied through `panel_timing`.
    if (!cfg.has_panel_timing) return core.err_invalid_arg;
    if (@as(u64, cfg.framebuffer_bytes) < neededBytes(cfg.width_px, cfg.height_px)) {
        return core.err_invalid_arg;
    }
    return core.err_ok;
}

/// The caps half of `internal_eink_snapshot`. E-paper holds its image without
/// scanning, so it reports partial update and no continuous refresh, and it
/// carries the known GC16 latency.
pub fn capsFor(width_px: u16, height_px: u16) core.Caps {
    return .{
        .width_px = width_px,
        .height_px = height_px,
        .pixfmt = core.pixfmt_rgb565,
        .stride_bytes = strideBytes(width_px),
        .refresh_latency_us_typ = eink.refresh_quality_us,
        .supports_partial_update = true,
        .continuous_refresh = false,
    };
}

/// The framebuffer half of `internal_eink_snapshot`: the app keeps painting
/// canonical RGB565, and flush converts it on the way to the panel.
pub fn fbFor(pixels: ?*anyopaque, width_px: u16, height_px: u16) core.Fb {
    return .{
        .pixels = pixels,
        .width_px = width_px,
        .height_px = height_px,
        .stride_bytes = strideBytes(width_px),
        .pixfmt = core.pixfmt_rgb565,
    };
}

/// `internal_eink_check_rect`: four sequential checks, so each way out of the
/// decision is reachable on its own and both sums are 32-bit.
pub fn checkRect(caps: core.Caps, r: core.Rect) u16 {
    if (r.x > caps.width_px) return core.err_invalid_arg;
    if (r.y > caps.height_px) return core.err_invalid_arg;
    if (@as(u32, r.x) + @as(u32, r.w) > @as(u32, caps.width_px)) return core.err_invalid_arg;
    if (@as(u32, r.y) + @as(u32, r.h) > @as(u32, caps.height_px)) return core.err_invalid_arg;
    return core.err_ok;
}

/// Pack one RGB565 span into `dst` as 4 bpp greyscale, two pixels per byte,
/// the first pixel in the high nibble.
///
/// The controller keeps only the high nibble of an 8 bpp byte, so dropping the
/// low nibble costs nothing optically and halves the bytes on the wire. An odd
/// trailing pixel is paired with white so the row still ends on a byte
/// boundary, which is what the controller's row stride assumes.
pub fn packRow4bpp(src: []const u16, dst: []u8) void {
    std.debug.assert(dst.len >= packedRowBytes(@intCast(src.len)));
    var col: usize = 0;
    while (col < src.len) : (col += eink.px_per_byte_4bpp) {
        const hi_px = lumaFromRgb565(src[col]);
        const next = col + 1;
        const lo_px: u8 = if (next < src.len)
            lumaFromRgb565(src[next])
        else
            eink.white_nibble << eink.nibble_shift;
        const hi_n = (hi_px >> eink.nibble_shift) & eink.nibble_mask;
        const lo_n = (lo_px >> eink.nibble_shift) & eink.nibble_mask;
        dst[col / eink.px_per_byte_4bpp] = (hi_n << eink.nibble_shift) | lo_n;
    }
}

/// Where one row of `rect` starts, in pixels from the framebuffer origin.
pub fn rowOffsetPx(fb_width_px: u16, rect: core.Rect, row: u16) u32 {
    return ((@as(u32, rect.y) + @as(u32, row)) * @as(u32, fb_width_px)) + @as(u32, rect.x);
}

/// Total pixels in the bound framebuffer, which is what `clear` fills.
pub fn pixelCount(fb: core.Fb) u32 {
    return @as(u32, fb.width_px) * @as(u32, fb.height_px);
}

/// The context a successful deinit leaves behind.
pub fn released(ctx: Ctx) Ctx {
    var out = ctx;
    out.initialised = false;
    out.fb.pixels = null;
    return out;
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

test "luma of pure black and pure white" {
    try std.testing.expectEqual(@as(u8, 0), implementation.lumaFromRgb565(0x0000));
    try std.testing.expectEqual(@as(u8, 255), implementation.lumaFromRgb565(0xFFFF));
}

test "luma weights the green channel most" {
    const red = implementation.lumaFromRgb565(0xF800);
    const green = implementation.lumaFromRgb565(0x07E0);
    const blue = implementation.lumaFromRgb565(0x001F);
    try std.testing.expect(green > red);
    try std.testing.expect(red > blue);
    // Rec.601 at 8 bits: 0.299, 0.587, 0.114 of 255.
    try std.testing.expectEqual(@as(u8, 76), red);
    try std.testing.expectEqual(@as(u8, 149), green);
    try std.testing.expectEqual(@as(u8, 28), blue);
}

test "channel expansion is bit replication, not a bare shift" {
    // 5-bit 0x10 replicates to 0x84, not 0x80, and 6-bit 0x20 to 0x82.
    const grey = implementation.lumaFromRgb565((0x10 << 11) | (0x20 << 5) | 0x10);
    try std.testing.expectEqual(@as(u8, 130), grey);
}

test "waveform mapping: fast is A2, init is INIT, quality is GC16" {
    try std.testing.expectEqual(implementation.Waveform.a2, implementation.waveformFor(core.refresh_fast));
    try std.testing.expectEqual(implementation.Waveform.init, implementation.waveformFor(core.refresh_init));
    try std.testing.expectEqual(implementation.Waveform.gc16, implementation.waveformFor(core.refresh_quality));
}

test "an unknown hint falls back to GC16" {
    try std.testing.expectEqual(implementation.Waveform.gc16, implementation.waveformFor(0xEE));
}

test "waveform numbering matches the HAL enum" {
    try std.testing.expectEqual(@as(u32, 0), @backingInt(implementation.Waveform.init));
    try std.testing.expectEqual(@as(u32, 2), @backingInt(implementation.Waveform.gc16));
    try std.testing.expectEqual(@as(u32, 3), @backingInt(implementation.Waveform.a2));
    try std.testing.expectEqual(@as(u32, 2), @backingInt(implementation.PixelFormat.bpp4));
}

test "a good cfg is accepted" {
    try std.testing.expectEqual(core.err_ok, implementation.validateCfg(goodCfg()));
}

test "a null framebuffer is refused first" {
    var cfg = goodCfg();
    cfg.has_framebuffer = false;
    cfg.width_px = 0;
    try std.testing.expectEqual(core.err_null_ptr, implementation.validateCfg(cfg));
}

test "either zero dimension is refused" {
    var w = goodCfg();
    w.width_px = 0;
    try std.testing.expectEqual(core.err_invalid_arg, implementation.validateCfg(w));
    var h = goodCfg();
    h.height_px = 0;
    try std.testing.expectEqual(core.err_invalid_arg, implementation.validateCfg(h));
}

test "a non-RGB565 format is not supported" {
    var cfg = goodCfg();
    cfg.pixfmt = core.pixfmt_grey4;
    try std.testing.expectEqual(core.err_not_supported, implementation.validateCfg(cfg));
}

test "a row wider than the bounded scratch line is refused" {
    var cfg = goodCfg();
    cfg.width_px = @intCast(eink.line_max_px);
    cfg.height_px = 1;
    cfg.framebuffer_bytes = eink.line_max_px * 2;
    try std.testing.expectEqual(core.err_ok, implementation.validateCfg(cfg));
    cfg.width_px = @intCast(eink.line_max_px + 1);
    try std.testing.expectEqual(core.err_invalid_arg, implementation.validateCfg(cfg));
}

test "the BSP must supply the IT8951 descriptor" {
    var cfg = goodCfg();
    cfg.has_panel_timing = false;
    try std.testing.expectEqual(core.err_invalid_arg, implementation.validateCfg(cfg));
}

test "a buffer one byte short of the geometry is refused" {
    var cfg = goodCfg();
    cfg.framebuffer_bytes -= 1;
    try std.testing.expectEqual(core.err_invalid_arg, implementation.validateCfg(cfg));
}

test "the buffer-size math does not wrap at the widest geometry" {
    // The row cap keeps a real e-ink cfg inside u32, so this pins the
    // arithmetic itself rather than a rejection: 65535 rows of a 4096-pixel
    // row is 536862720 bytes, and nothing about it wraps.
    try std.testing.expectEqual(@as(u64, 4096) * 2 * 65535, implementation.neededBytes(4096, 65535));
    try std.testing.expectEqual(@as(u64, 65535) * 2 * 65535, implementation.neededBytes(65535, 65535));
}

test "caps report partial update, no continuous refresh, and GC16 latency" {
    const caps = implementation.capsFor(320, 240);
    try std.testing.expectEqual(@as(u16, 320), caps.width_px);
    try std.testing.expectEqual(@as(u32, 640), caps.stride_bytes);
    try std.testing.expectEqual(eink.refresh_quality_us, caps.refresh_latency_us_typ);
    try std.testing.expect(caps.supports_partial_update);
    try std.testing.expect(!caps.continuous_refresh);
    try std.testing.expectEqual(core.pixfmt_rgb565, caps.pixfmt);
}

test "the framebuffer snapshot hands back the caller's own buffer" {
    var buf: [8]u16 = undefined;
    const fb = implementation.fbFor(&buf, 4, 2);
    try std.testing.expectEqual(@as(?*anyopaque, &buf), fb.pixels);
    try std.testing.expectEqual(@as(u32, 8), fb.stride_bytes);
    try std.testing.expectEqual(@as(u32, 8), implementation.pixelCount(fb));
}

test "a rectangle inside the panel is accepted" {
    const caps = implementation.capsFor(320, 240);
    try std.testing.expectEqual(core.err_ok, implementation.checkRect(caps, .{ .x = 8, .y = 8, .w = 16, .h = 16 }));
}

test "each rect bound is refused on its own" {
    const caps = implementation.capsFor(320, 240);
    try std.testing.expectEqual(core.err_invalid_arg, implementation.checkRect(caps, .{ .x = 321, .y = 0, .w = 0, .h = 0 }));
    try std.testing.expectEqual(core.err_invalid_arg, implementation.checkRect(caps, .{ .x = 0, .y = 241, .w = 0, .h = 0 }));
    try std.testing.expectEqual(core.err_invalid_arg, implementation.checkRect(caps, .{ .x = 300, .y = 0, .w = 21, .h = 1 }));
    try std.testing.expectEqual(core.err_invalid_arg, implementation.checkRect(caps, .{ .x = 0, .y = 220, .w = 1, .h = 21 }));
}

test "a full-panel rectangle sits exactly on the bound" {
    const caps = implementation.capsFor(320, 240);
    try std.testing.expectEqual(core.err_ok, implementation.checkRect(caps, .{ .x = 0, .y = 0, .w = 320, .h = 240 }));
}

test "packed row bytes round up for an odd width" {
    try std.testing.expectEqual(@as(u32, 2), implementation.packedRowBytes(4));
    try std.testing.expectEqual(@as(u32, 3), implementation.packedRowBytes(5));
    try std.testing.expectEqual(@as(u32, 1), implementation.packedRowBytes(1));
}

test "packing keeps the high nibble, first pixel high" {
    const src = [_]u16{ 0x0000, 0xFFFF };
    var dst: [1]u8 = undefined;
    implementation.packRow4bpp(&src, &dst);
    // black -> luma 0 -> nibble 0; white -> luma 255 -> nibble 0xF.
    try std.testing.expectEqual(@as(u8, 0x0F), dst[0]);
}

test "an odd trailing pixel is paired with white" {
    const src = [_]u16{0x0000};
    var dst: [1]u8 = undefined;
    implementation.packRow4bpp(&src, &dst);
    try std.testing.expectEqual(@as(u8, 0x0F), dst[0]);
}

test "packing a longer row fills exactly the packed byte count" {
    const src = [_]u16{ 0xFFFF, 0xFFFF, 0xFFFF, 0x0000, 0xFFFF };
    var dst: [4]u8 = .{ 0xAA, 0xAA, 0xAA, 0xAA };
    implementation.packRow4bpp(&src, dst[0..3]);
    try std.testing.expectEqual(@as(u8, 0xFF), dst[0]);
    try std.testing.expectEqual(@as(u8, 0xF0), dst[1]);
    try std.testing.expectEqual(@as(u8, 0xFF), dst[2]);
    // The byte past the packed row is untouched.
    try std.testing.expectEqual(@as(u8, 0xAA), dst[3]);
}

test "row offsets walk the framebuffer by whole rows" {
    const rect: core.Rect = .{ .x = 4, .y = 2, .w = 8, .h = 3 };
    try std.testing.expectEqual(@as(u32, 2 * 320 + 4), implementation.rowOffsetPx(320, rect, 0));
    try std.testing.expectEqual(@as(u32, 4 * 320 + 4), implementation.rowOffsetPx(320, rect, 2));
}

test "a released context forgets the buffer but keeps its geometry" {
    var buf: [8]u16 = undefined;
    const ctx: implementation.Ctx = .{
        .caps = implementation.capsFor(4, 2),
        .fb = implementation.fbFor(&buf, 4, 2),
        .initialised = true,
    };
    const after = implementation.released(ctx);
    try std.testing.expect(!after.initialised);
    try std.testing.expectEqual(@as(?*anyopaque, null), after.fb.pixels);
    try std.testing.expectEqual(@as(u16, 4), after.caps.width_px);
}
