//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported API for the board-independent GLCDC/LCD backend of the display PAL,
//! `ra8_display_pal_lcd`: the `BackendIface` rows the GLCDC panel is driven
//! through, injectable `LcdBoardHooks` (panel power, reset, GLCDC pin routing,
//! settle delay, default timing), the vtable a caller binds by address, and
//! the typed `display_pal_bind_glcdc` / `display_pal_bind_glcdc_with_hooks`
//! helpers.
//!
//! Two compile-time behaviours are build options here:
//! `off-target` drops the ARM barrier for the host, and
//! `boot-enable-cache-mpu` keeps the D-cache clean that a cacheable
//! framebuffer needs.

const std = @import("std");
const build_config = @import("build_config");
const impl = @import("internal/lcd.zig");
const core = impl.core;
pub const pal = @import("ra8_display_pal.zig");

const tag = "ra8_display_pal_lcd";

const fw_core = @import("fw_core");
const hal_abi = @import("ra8_hal").abi;
const ra8_log_emit_error = fw_core.log.emitError;
const ra8_delay_ms = fw_core.time.delayMs;
fn ra8_glcdc_init(cfg: *const GlcdcConfig) u16 {
    return hal_abi.ra8_glcdc_init(cfg);
}
const ra8_glcdc_set_background_color = hal_abi.ra8_glcdc_set_background_color;
const ra8_glcdc_start = hal_abi.ra8_glcdc_start;
const ra8_glcdc_layer1_show = hal_abi.ra8_glcdc_layer1_show;
const ra8_glcdc_deinit = hal_abi.ra8_glcdc_deinit;
const ra8_cache_dcache_clean_by_addr = hal_abi.ra8_cache_dcache_clean_by_addr;

/// Parallel-RGB888 bus format code (independent of the RGB565 framebuffer format).
pub const board_glcdc_fmt_rgb888: u8 = 0;
/// Parallel-RGB666 bus format code.
pub const board_glcdc_fmt_rgb666: u8 = 1;
/// Parallel-RGB565 bus format code.
pub const board_glcdc_fmt_rgb565: u8 = 2;
/// GLCDC RGB565 format code, the GR1 plane's `FLM6.FORMAT` code.
const glcdc_fmt_rgb565: u8 = 0x2;

/// The panel's raw RGB timing, supplied by the board BSP or application
/// and passed through by value.
pub const GlcdcTiming = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

/// Standard 7.0" ER-TFT070-6 1024x600 Parallel RGB GLCDC timing preset
/// (shared by EK-RA8D2 J1 panel and ra8-espresso-controller).
pub const er_tft070_6_timing: GlcdcTiming = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

/// What the GLCDC HAL is programmed from.
pub const GlcdcConfig = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: u8 = 0,
    timing: GlcdcTiming = .{},
};

/// The half of a display config an application owns.
pub const FbCfg = extern struct {
    pixels: ?*anyopaque = null,
    bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
};

/// Injectable board hooks for GLCDC LCD bring-up and teardown. Replaces any
/// hardcoded board BSP import so EK-RA8D2, RA8P1, `ra8-espresso-controller`
/// (`ER-TFT070-6` 1024x600), and custom boards all bind cleanly.
pub const LcdBoardHooks = struct {
    panel_power_on: ?*const fn (?*anyopaque) u16 = null,
    panel_reset: ?*const fn (?*anyopaque) u16 = null,
    glcdc_pins_init: ?*const fn (?*anyopaque, u8) u16 = null,
    panel_power_off: ?*const fn (?*anyopaque) u16 = null,
    ctx: ?*anyopaque = null,
    bus_fmt: u8 = board_glcdc_fmt_rgb888,
    settle_ms: u32 = impl.lcd.settle_ms,
    default_timing: ?GlcdcTiming = null,

    /// Build `LcdBoardHooks` from context-free board ABI functions such as
    /// `board.abi.ra8_board_lcd_panel_power_on` and `board.abi.ra8_board_glcdc_init`.
    pub fn fromStateless(
        comptime power_on: ?*const fn () u16,
        comptime pins_init: ?*const fn (u8) u16,
    ) LcdBoardHooks {
        const Wrap = struct {
            fn callPowerOn(_: ?*anyopaque) u16 {
                return power_on.?();
            }
            fn callPinsInit(_: ?*anyopaque, fmt: u8) u16 {
                return pins_init.?(fmt);
            }
        };
        return .{
            .panel_power_on = if (power_on != null) Wrap.callPowerOn else null,
            .glcdc_pins_init = if (pins_init != null) Wrap.callPinsInit else null,
        };
    }
};

comptime {
    std.debug.assert(@sizeOf(GlcdcTiming) == 16);
    std.debug.assert(@offsetOf(GlcdcConfig, "width_px") == 4);
    std.debug.assert(@offsetOf(GlcdcConfig, "format") == 8);
    std.debug.assert(@offsetOf(GlcdcConfig, "timing") == 10);
    std.debug.assert(@offsetOf(FbCfg, "bytes") == @sizeOf(usize));
    std.debug.assert(@offsetOf(FbCfg, "width_px") == @sizeOf(usize) + 4);
    std.debug.assert(@offsetOf(FbCfg, "pixfmt") == @sizeOf(usize) + 8);
}

var s_lcd_ctx: impl.Ctx = .{};
var s_board_hooks: LcdBoardHooks = .{};

/// Install board-specific LCD hooks used during GLCDC bring-up and teardown.
pub fn setBoardHooks(next: LcdBoardHooks) void {
    s_board_hooks = next;
}

/// Inspect the currently installed LCD board hooks.
pub fn getBoardHooks() LcdBoardHooks {
    return s_board_hooks;
}

/// Reset LCD board hooks to no-op defaults.
pub fn resetBoardHooks() void {
    s_board_hooks = .{};
}

fn nullPtr(message: [:0]const u8) u16 {
    ra8_log_emit_error(tag, message.ptr);
    return core.err_null_ptr;
}

inline fn dsb() void {
    if (!build_config.off_target) {
        asm volatile ("dsb sy" ::: .{ .memory = true });
    }
}

fn cleanDCache(addr: ?*const anyopaque, bytes: u32) u16 {
    if (build_config.boot_enable_cache_mpu) {
        return ra8_cache_dcache_clean_by_addr(addr, bytes);
    }
    return core.err_ok;
}

/// Panel bring-up sequence: optional board power-on, optional board reset,
/// optional board GLCDC pin routing, settle delay, GLCDC HAL init/bg/start,
/// and layer-1 enable. Bails out on the first error.
fn bringupPanel(cfg: *const pal.Config, timing: *const GlcdcTiming) u16 {
    const fb_addr = std.math.cast(u32, @intFromPtr(cfg.framebuffer)) orelse return core.err_invalid_arg;

    if (s_board_hooks.panel_power_on) |power_on| {
        const err = power_on(s_board_hooks.ctx);
        if (err != core.err_ok) return err;
    }

    if (s_board_hooks.panel_reset) |reset_fn| {
        const err = reset_fn(s_board_hooks.ctx);
        if (err != core.err_ok) return err;
    }

    if (s_board_hooks.glcdc_pins_init) |pins_init| {
        const err = pins_init(s_board_hooks.ctx, s_board_hooks.bus_fmt);
        if (err != core.err_ok) return err;
    }

    if (s_board_hooks.settle_ms > 0) {
        ra8_delay_ms(s_board_hooks.settle_ms);
    }

    const glcdc_cfg: GlcdcConfig = .{
        .framebuffer_addr = fb_addr,
        .width_px = cfg.width_px,
        .height_px = cfg.height_px,
        .format = glcdc_fmt_rgb565,
        .timing = timing.*,
    };
    var err = ra8_glcdc_init(&glcdc_cfg);
    if (err != core.err_ok) return err;

    err = ra8_glcdc_set_background_color(impl.lcd.bg_color_black);
    if (err != core.err_ok) return err;

    err = ra8_glcdc_start(true);
    if (err != core.err_ok) return err;

    return ra8_glcdc_layer1_show(fb_addr);
}

fn lcdInit(cfg: ?*const pal.Config, out_ctx: ?*?*anyopaque) u16 {
    const config = cfg orelse return nullPtr("cfg");
    const out = out_ctx orelse return nullPtr("out_ctx");

    const effective_timing: ?*const GlcdcTiming = if (config.panel_timing) |ptr|
        @ptrCast(@alignCast(ptr))
    else if (s_board_hooks.default_timing) |*def|
        def
    else
        null;

    const view: core.CfgView = .{
        .has_framebuffer = config.framebuffer != null,
        .width_px = config.width_px,
        .height_px = config.height_px,
        .pixfmt = config.pixfmt,
        .has_panel_timing = effective_timing != null,
        .framebuffer_bytes = config.framebuffer_bytes,
    };
    const v = impl.validateCfg(view);
    if (v != core.err_ok) {
        if (v == core.err_null_ptr) ra8_log_emit_error(tag, "cfg->framebuffer");
        return v;
    }
    if (s_lcd_ctx.started) {
        ra8_log_emit_error(tag, "internal_lcd_init: already started");
        return core.err_busy;
    }

    const timing = effective_timing orelse return nullPtr("cfg->panel_timing");
    const err = bringupPanel(config, timing);
    if (err != core.err_ok) return err;

    s_lcd_ctx.caps = impl.capsFor(config.width_px, config.height_px);
    s_lcd_ctx.fb = impl.fbFor(config.framebuffer, config.width_px, config.height_px);
    s_lcd_ctx.started = true;
    out.* = &s_lcd_ctx;
    return core.err_ok;
}

fn lcdGetCaps(ctx: ?*const anyopaque, out: ?*core.Caps) u16 {
    const context: *const impl.Ctx = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    const destination = out orelse return nullPtr("out");
    destination.* = context.caps;
    return core.err_ok;
}

fn lcdGetFramebuffer(ctx: ?*const anyopaque, out: ?*core.Fb) u16 {
    const context: *const impl.Ctx = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    const destination = out orelse return nullPtr("out");
    destination.* = context.fb;
    return core.err_ok;
}

fn lcdFlush(ctx: ?*anyopaque, rect: core.Rect, hint: u8) u16 {
    _ = hint;
    const context: *const impl.Ctx = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    const v = impl.checkRect(context.caps, rect);
    if (v != core.err_ok) return v;

    const base: ?[*]const u8 = @ptrCast(context.fb.pixels);
    if (base) |pixels| {
        const cache_err = cleanDCache(pixels + impl.rowSpanOffset(context.fb, rect), impl.rowSpanBytes(context.fb, rect));
        if (cache_err != core.err_ok) {
            ra8_log_emit_error(tag, "lcd_flush: dcache_clean failed");
            return cache_err;
        }
    }
    dsb();
    return core.err_ok;
}

fn lcdClear(ctx: ?*anyopaque, color: u32) u16 {
    const context: *impl.Ctx = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    const pixels: ?[*]u16 = @ptrCast(@alignCast(context.fb.pixels));
    if (pixels) |buffer| {
        const rgb565 = impl.rgb565Of(color);
        for (buffer[0..impl.pixelCount(context.fb)]) |*pixel| pixel.* = rgb565;
        const cache_err = cleanDCache(buffer, impl.wholeFbBytes(context.fb));
        if (cache_err != core.err_ok) {
            ra8_log_emit_error(tag, "lcd_clear: dcache_clean failed");
            return cache_err;
        }
    }
    dsb();
    return core.err_ok;
}

fn lcdDeinit(ctx: ?*anyopaque) u16 {
    const context: *impl.Ctx = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    var first_err = ra8_glcdc_deinit();
    if (s_board_hooks.panel_power_off) |power_off| {
        const err = power_off(s_board_hooks.ctx);
        if (first_err == core.err_ok and err != core.err_ok) first_err = err;
    }
    context.started = false;
    context.fb = impl.releasedFb(context.fb);
    return first_err;
}

/// The vtable a caller binds by address through `Cfg.iface`.
pub const backend_lcd_ra8_glcdc: pal.BackendIface = .{
    .init = &lcdInit,
    .get_caps = &lcdGetCaps,
    .get_framebuffer = &lcdGetFramebuffer,
    .flush = &lcdFlush,
    .clear = &lcdClear,
    .deinit = &lcdDeinit,
};

/// Typed GLCDC bind helper. Uses currently installed `LcdBoardHooks`.
pub fn display_pal_bind_glcdc(
    out: ?*?*pal.Handle,
    fb: ?*const FbCfg,
    timing: ?*const GlcdcTiming,
) u16 {
    const destination = out orelse return nullPtr("out must not be nullptr");
    const framebuffer = fb orelse return nullPtr("fb must not be nullptr");
    if (framebuffer.pixels == null) return nullPtr("fb->pixels must not be nullptr");
    const panel_timing = timing orelse return nullPtr("timing must not be nullptr");

    const cfg: pal.Config = .{
        .iface = &backend_lcd_ra8_glcdc,
        .framebuffer = framebuffer.pixels,
        .framebuffer_bytes = framebuffer.bytes,
        .width_px = framebuffer.width_px,
        .height_px = framebuffer.height_px,
        .pixfmt = framebuffer.pixfmt,
        .panel_timing = panel_timing,
    };
    return pal.display_init(&cfg, destination);
}

/// Install board hooks and bind GLCDC in one call. If `timing` is null, falls
/// back to `hooks.default_timing` when present.
pub fn display_pal_bind_glcdc_with_hooks(
    out: ?*?*pal.Handle,
    fb: ?*const FbCfg,
    timing: ?*const GlcdcTiming,
    hooks: LcdBoardHooks,
) u16 {
    setBoardHooks(hooks);
    const resolved_timing: ?*const GlcdcTiming = if (timing) |t|
        t
    else if (s_board_hooks.default_timing) |*def|
        def
    else
        null;
    return display_pal_bind_glcdc(out, fb, resolved_timing);
}

/// Test-only reset of the module-static context and board hooks.
pub fn testResetContext() void {
    s_lcd_ctx = .{};
    s_board_hooks = .{};
}

test {
    _ = lcd_abi_tests;
}

const lcd_abi_tests = struct {
    const testing = std.testing;
    const lcd = @import("ra8_display_pal_lcd.zig");
    const test_fw_core = @import("fw_core");
    const test_ra8_hal = @import("ra8_hal");

    var s_dcache_err: u16 = 0;
    var s_dcache_calls: usize = 0;
    var s_log_errors: usize = 0;
    var s_glcdc_init_calls: usize = 0;
    var s_last_glcdc_cfg: lcd.GlcdcConfig = .{};
    var s_last_delay_ms: u32 = 0;
    var s_fb: [16 * 8]u16 align(64) = @splat(0);
    var s_fb_1024x600: [1024 * 600]u16 align(64) = @splat(0);

    var s_seq: [16]u8 = @splat(0);
    var s_seq_len: usize = 0;
    var s_last_bus_fmt: u8 = 0xFF;
    var s_power_on_err: u16 = 0;
    var s_reset_err: u16 = 0;
    var s_pins_err: u16 = 0;

    fn push(ch: u8) void {
        if (s_seq_len < s_seq.len) {
            s_seq[s_seq_len] = ch;
            s_seq_len += 1;
        }
    }

    fn mockLogEmitError(_: [*:0]const u8, _: [*:0]const u8) void {
        s_log_errors += 1;
    }
    fn mockLogEmitInfo(_: [*:0]const u8, _: [*:0]const u8) void {}
    fn mockDelayMs(ms: u32) void {
        s_last_delay_ms = ms;
        push('W');
    }
    fn mockBoardPowerOn(_: ?*anyopaque) u16 {
        push('P');
        return s_power_on_err;
    }
    fn mockBoardReset(_: ?*anyopaque) u16 {
        push('R');
        return s_reset_err;
    }
    fn mockBoardPinsInit(_: ?*anyopaque, fmt: u8) u16 {
        s_last_bus_fmt = fmt;
        push('G');
        return s_pins_err;
    }
    fn mockBoardPowerOff(_: ?*anyopaque) u16 {
        push('O');
        return 0;
    }

    fn mockGlcdcInit(raw_cfg: *const anyopaque) u16 {
        const cfg: *const lcd.GlcdcConfig = @ptrCast(@alignCast(raw_cfg));
        s_last_glcdc_cfg = cfg.*;
        s_glcdc_init_calls += 1;
        push('I');
        return 0;
    }
    fn mockGlcdcSetBackgroundColor(_: u32) u16 {
        push('B');
        return 0;
    }
    fn mockGlcdcStart(_: bool) u16 {
        push('S');
        return 0;
    }
    fn mockGlcdcLayer1Show(_: u32) u16 {
        push('L');
        return 0;
    }
    fn mockGlcdcDeinit() u16 {
        push('D');
        return 0;
    }
    fn mockCacheDcacheCleanByAddr(_: ?*const anyopaque, _: u32) u16 {
        s_dcache_calls += 1;
        return s_dcache_err;
    }

    fn installMocks() void {
        s_dcache_err = 0;
        s_dcache_calls = 0;
        s_log_errors = 0;
        s_glcdc_init_calls = 0;
        s_last_glcdc_cfg = .{};
        s_last_delay_ms = 0;
        s_seq = @splat(0);
        s_seq_len = 0;
        s_last_bus_fmt = 0xFF;
        s_power_on_err = 0;
        s_reset_err = 0;
        s_pins_err = 0;
        test_fw_core.log.on_error = mockLogEmitError;
        test_fw_core.log.on_info = mockLogEmitInfo;
        test_fw_core.time.on_delay_ms = mockDelayMs;
        test_ra8_hal.abi.on_glcdc_init = mockGlcdcInit;
        test_ra8_hal.abi.on_glcdc_set_background_color = mockGlcdcSetBackgroundColor;
        test_ra8_hal.abi.on_glcdc_start = mockGlcdcStart;
        test_ra8_hal.abi.on_glcdc_layer1_show = mockGlcdcLayer1Show;
        test_ra8_hal.abi.on_glcdc_deinit = mockGlcdcDeinit;
        test_ra8_hal.abi.on_cache_dcache_clean_by_addr = mockCacheDcacheCleanByAddr;
    }

    test "lcdFlush and lcdClear propagate ra8_cache_dcache_clean_by_addr failures" {
        installMocks();
        lcd.testResetContext();

        @memset(&s_fb, 0);
        const timing: lcd.GlcdcTiming = .{ .h_active = 16, .v_active = 8 };
        const cfg: pal.Config = .{
            .iface = &lcd.backend_lcd_ra8_glcdc,
            .framebuffer = @ptrCast(&s_fb),
            .framebuffer_bytes = @sizeOf(@TypeOf(s_fb)),
            .width_px = 16,
            .height_px = 8,
            .pixfmt = 0,
            .panel_timing = &timing,
        };

        var ctx: ?*anyopaque = null;
        try testing.expectEqual(@as(u16, 0), lcd.backend_lcd_ra8_glcdc.init.?(&cfg, &ctx));
        defer _ = lcd.backend_lcd_ra8_glcdc.deinit.?(ctx);

        const rect: pal.Rect = .{ .x = 0, .y = 0, .w = 16, .h = 4 };
        try testing.expectEqual(@as(u16, 0), lcd.backend_lcd_ra8_glcdc.flush.?(ctx, rect, 0));
        try testing.expectEqual(@as(u16, 0), lcd.backend_lcd_ra8_glcdc.clear.?(ctx, 0x0011_2233));
        try testing.expectEqual(@as(usize, 2), s_dcache_calls);
        try testing.expectEqual(@as(usize, 0), s_log_errors);

        s_dcache_err = 0x504;
        try testing.expectEqual(@as(u16, 0x504), lcd.backend_lcd_ra8_glcdc.flush.?(ctx, rect, 0));
        try testing.expectEqual(@as(u16, 0x504), lcd.backend_lcd_ra8_glcdc.clear.?(ctx, 0x0044_5566));
        try testing.expectEqual(@as(usize, 4), s_dcache_calls);
        try testing.expectEqual(@as(usize, 2), s_log_errors);
    }

    test "lcdInit rejects null panel_timing and out-of-range 64-bit framebuffer before GLCDC init" {
        installMocks();
        lcd.testResetContext();

        const timing: lcd.GlcdcTiming = .{ .h_active = 16, .v_active = 8 };
        const no_timing_cfg: pal.Config = .{
            .iface = &lcd.backend_lcd_ra8_glcdc,
            .framebuffer = @ptrCast(&s_fb),
            .framebuffer_bytes = @sizeOf(@TypeOf(s_fb)),
            .width_px = 16,
            .height_px = 8,
            .pixfmt = 0,
            .panel_timing = null,
        };
        var ctx: ?*anyopaque = null;
        try testing.expectEqual(@as(u16, 0x103), lcd.backend_lcd_ra8_glcdc.init.?(&no_timing_cfg, &ctx));
        try testing.expectEqual(@as(usize, 0), s_glcdc_init_calls);

        if (@sizeOf(usize) > @sizeOf(u32)) {
            const high_addr: *anyopaque = @ptrFromInt(0x1_0000_0040);
            const bad_fb_cfg: pal.Config = .{
                .iface = &lcd.backend_lcd_ra8_glcdc,
                .framebuffer = high_addr,
                .framebuffer_bytes = @sizeOf(@TypeOf(s_fb)),
                .width_px = 16,
                .height_px = 8,
                .pixfmt = 0,
                .panel_timing = &timing,
            };
            try testing.expectEqual(@as(u16, 0x103), lcd.backend_lcd_ra8_glcdc.init.?(&bad_fb_cfg, &ctx));
            try testing.expectEqual(@as(usize, 0), s_glcdc_init_calls);
        }
    }

    test "custom LcdBoardHooks drive 1024x600 ER-TFT070-6 bring-up, timing, and teardown" {
        installMocks();
        lcd.testResetContext();
        defer lcd.resetBoardHooks();

        const fb_cfg: lcd.FbCfg = .{
            .pixels = @ptrCast(&s_fb_1024x600),
            .bytes = @sizeOf(@TypeOf(s_fb_1024x600)),
            .width_px = 1024,
            .height_px = 600,
            .pixfmt = core.pixfmt_rgb565,
        };
        const hooks: lcd.LcdBoardHooks = .{
            .panel_power_on = mockBoardPowerOn,
            .panel_reset = mockBoardReset,
            .glcdc_pins_init = mockBoardPinsInit,
            .panel_power_off = mockBoardPowerOff,
            .bus_fmt = lcd.board_glcdc_fmt_rgb666,
            .settle_ms = 50,
            .default_timing = lcd.er_tft070_6_timing,
        };

        var handle: ?*pal.Handle = null;
        try testing.expectEqual(
            @as(u16, 0),
            lcd.display_pal_bind_glcdc_with_hooks(&handle, &fb_cfg, null, hooks),
        );
        try testing.expect(handle != null);
        try testing.expectEqualStrings("PRGWIBSL", s_seq[0..s_seq_len]);
        try testing.expectEqual(lcd.board_glcdc_fmt_rgb666, s_last_bus_fmt);
        try testing.expectEqual(@as(u32, 50), s_last_delay_ms);
        try testing.expectEqual(@as(u16, 1024), s_last_glcdc_cfg.width_px);
        try testing.expectEqual(@as(u16, 600), s_last_glcdc_cfg.height_px);
        try testing.expectEqual(@as(u16, 1024), s_last_glcdc_cfg.timing.h_active);
        try testing.expectEqual(@as(u16, 600), s_last_glcdc_cfg.timing.v_active);
        try testing.expectEqual(@as(u16, 160), s_last_glcdc_cfg.timing.h_front);
        try testing.expectEqual(@as(u16, 23), s_last_glcdc_cfg.timing.v_back);

        try testing.expectEqual(@as(u16, 0), pal.display_deinit(handle));
        try testing.expectEqualStrings("PRGWIBSLDO", s_seq[0..s_seq_len]);
    }

    test "LcdBoardHooks errors short-circuit bring-up before GLCDC init" {
        installMocks();
        lcd.testResetContext();
        defer lcd.resetBoardHooks();

        lcd.setBoardHooks(.{
            .panel_power_on = mockBoardPowerOn,
            .panel_reset = mockBoardReset,
            .glcdc_pins_init = mockBoardPinsInit,
            .default_timing = lcd.er_tft070_6_timing,
        });
        const cfg: pal.Config = .{
            .iface = &lcd.backend_lcd_ra8_glcdc,
            .framebuffer = @ptrCast(&s_fb),
            .framebuffer_bytes = @sizeOf(@TypeOf(s_fb)),
            .width_px = 16,
            .height_px = 8,
            .pixfmt = 0,
            .panel_timing = null,
        };
        var ctx: ?*anyopaque = null;

        s_reset_err = 0x104;
        try testing.expectEqual(@as(u16, 0x104), lcd.backend_lcd_ra8_glcdc.init.?(&cfg, &ctx));
        try testing.expectEqualStrings("PR", s_seq[0..s_seq_len]);
        try testing.expectEqual(@as(usize, 0), s_glcdc_init_calls);
    }
};
