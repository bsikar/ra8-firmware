//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! IT8951 e-paper full + partial refresh via the display PAL.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ep_panel_w: u16 = 128;
const k_ep_panel_h: u16 = 128;
const k_ep_cell: u16 = 16;

const k_ep_box_x: u16 = 48;
const k_ep_box_y: u16 = 48;
const k_ep_box_w: u16 = 32;
const k_ep_box_h: u16 = 32;

const k_ep_white: u16 = 0xFFFF;
const k_ep_black: u16 = 0x0000;

const k_ep_spi_channel: u8 = 0;
const k_ep_spi_baud_hz: u32 = 10_000_000;
const k_ep_uart_baud: u32 = 115_200;
const k_ep_powerup_ms: u32 = 50;
const k_ep_heartbeat_ms: u32 = 500;

const k_ep_line_max: usize = 48;
const k_ep_dec_digits: usize = 10;
const k_ep_radix: u32 = 10;

// RA8_PIN(port, pin) = (port << 8) | pin
const k_ep_reset_pin: u16 = 0x0400; // P4_00
const k_ep_hrdy_pin: u16 = 0x0401; // P4_01

const k_ep_vcom_min_mv: u16 = 200;
const k_ep_vcom_max_mv: u16 = 4000;

const k_ra8_ok: c_int = 0;
const k_ra8_err_invalid_arg: c_int = 0x103;
const k_ra8_level_high: u8 = 1;
const k_ra8_pull_up: u8 = 1;
const k_ra8_spi_mode_0: u8 = 0;
const k_display_pixfmt_rgb565: u8 = 0;
const k_display_refresh_fast: u8 = 0;
const k_display_refresh_quality: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led3: u32 = 0x4;
const k_ra8_board_led_red: u8 = 2;
const k_ra8_board_led_blue: u8 = 0;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8PinInterface = extern struct {
    output_init: *const fn (?*anyopaque, u16, u8) callconv(.c) c_int,
    input_init: *const fn (?*anyopaque, u16, u8) callconv(.c) c_int,
    write: *const fn (?*anyopaque, u16, u8) callconv(.c) c_int,
    read: *const fn (?*anyopaque, u16, *u8) callconv(.c) c_int,
    toggle: *const fn (?*anyopaque, u16) callconv(.c) c_int,
    release: *const fn (?*anyopaque, u16) callconv(.c) c_int,
    ctx: ?*anyopaque,
};

const Ra8SpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: u8 = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

const Ra8IoSpiBus = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8SpiBusOps = extern struct {
    xfer8: ?*const fn (?*anyopaque, u8, ?*u8) callconv(.c) c_int = null,
    ctx: ?*anyopaque = null,
};

const Ra8EpaperWaveformCfg = extern struct {
    init: u8 = 0,
    du: u8 = 0,
    gc16: u8 = 0,
    a2: u8 = 0,
};

const Ra8EpaperCfg = extern struct {
    bus: Ra8SpiBusOps = .{},
    waveform: Ra8EpaperWaveformCfg = .{},
    reset_pin: u16 = 0,
    busy_pin: u16 = 0,
    panel_width: u16 = 0,
    panel_height: u16 = 0,
};

const DisplayCaps = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
    stride_bytes: u32 = 0,
    refresh_latency_us_typ: u32 = 0,
    supports_partial_update: bool = false,
    continuous_refresh: bool = false,
};

const DisplayFb = extern struct {
    pixels: ?[*]u16 = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: u8 = 0,
};

const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

const DisplayCfg = extern struct {
    iface: *const anyopaque,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
    panel_timing: ?*const anyopaque = null,
};

const Ra8EpdCalLimitsMv = extern struct {
    min_mv: u16 = 0,
    max_mv: u16 = 0,
};

const Ra8EpdCalPanelOps = extern struct {
    get: ?*const fn (?*anyopaque, *u16) callconv(.c) c_int = null,
    set: ?*const fn (?*anyopaque, u16) callconv(.c) c_int = null,
    ctx: ?*anyopaque = null,
};

const Ra8EpdCalStore = extern struct {
    read: ?*const fn (?*anyopaque, [*]u8, usize) callconv(.c) c_int = null,
    write: ?*const fn (?*anyopaque, [*]const u8, usize) callconv(.c) c_int = null,
    ctx: ?*anyopaque = null,
};

const Ra8EpdCalCfg = extern struct {
    limits: Ra8EpdCalLimitsMv = .{},
    panel: Ra8EpdCalPanelOps = .{},
    store: Ra8EpdCalStore = .{},
    provisioned_mv: u16 = 0,
    has_provisioned: bool = false,
};

const Ra8EpdCalResult = extern struct {
    vcom_mv: u16 = 0,
    source: u8 = 0,
};

extern const k_display_backend_eink_it8951: u8;

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) c_int {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) c_int {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_on(led: u8) c_int {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) c_int {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;
extern fn ra8_now_ms() u32;
extern fn ra8_pin_interface_default() *const Ra8PinInterface;
inline fn ra8_spi_init(channel: u8, cfg: *const Ra8SpiCfg) c_int {
    const Abi = struct {
        extern fn ra8_spi_init(channel: u8, cfg: *const Ra8SpiCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_spi_init(channel, cfg));
}
inline fn ra8_io_spi_bus_bind_spi_b(bus: *Ra8IoSpiBus, channel: u8) c_int {
    const Abi = struct {
        extern fn ra8_io_spi_bus_bind_spi_b(bus: *Ra8IoSpiBus, channel: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_spi_bus_bind_spi_b(bus, channel));
}
inline fn ra8_io_spi_bus_as_ops(bus: *const Ra8IoSpiBus, out: *Ra8SpiBusOps) c_int {
    const Abi = struct {
        extern fn ra8_io_spi_bus_as_ops(bus: *const Ra8IoSpiBus, out: *Ra8SpiBusOps) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_spi_bus_as_ops(bus, out));
}
inline fn ra8_epaper_waveform_cfg_for_lut(lut: [*:0]const u8, out_cfg: *Ra8EpaperWaveformCfg) c_int {
    const Abi = struct {
        extern fn ra8_epaper_waveform_cfg_for_lut(lut: [*:0]const u8, out_cfg: *Ra8EpaperWaveformCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_epaper_waveform_cfg_for_lut(lut, out_cfg));
}
inline fn ra8_epaper_get_vcom(out_mv: *u16) c_int {
    const Abi = struct {
        extern fn ra8_epaper_get_vcom(out_mv: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_epaper_get_vcom(out_mv));
}
inline fn ra8_epaper_set_vcom(mv: u16) c_int {
    const Abi = struct {
        extern fn ra8_epaper_set_vcom(mv: u16) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_epaper_set_vcom(mv));
}
extern fn fw_epd_cal_resolve(cfg: *const Ra8EpdCalCfg, out_result: *Ra8EpdCalResult) c_int;
extern fn fw_epd_cal_apply(cfg: *const Ra8EpdCalCfg, result: *const Ra8EpdCalResult) c_int;
inline fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) c_int {
    const Abi = struct {
        extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.display_init(cfg, out_handle));
}
inline fn display_get_caps(d: *const anyopaque, out: *DisplayCaps) c_int {
    const Abi = struct {
        extern fn display_get_caps(d: *const anyopaque, out: *DisplayCaps) callconv(.c) u16;
    };
    return @intCast(Abi.display_get_caps(d, out));
}
inline fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) c_int {
    const Abi = struct {
        extern fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) callconv(.c) u16;
    };
    return @intCast(Abi.display_get_framebuffer(d, out));
}
inline fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) c_int {
    const Abi = struct {
        extern fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) callconv(.c) u16;
    };
    return @intCast(Abi.display_flush(d, rect, hint));
}
extern fn display_full_rect(d: *const anyopaque) DisplayRect;
inline fn display_deinit(d: *const anyopaque) c_int {
    const Abi = struct {
        extern fn display_deinit(d: *const anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.display_deinit(d));
}

var s_framebuffer: [@as(usize, k_ep_panel_w) * @as(usize, k_ep_panel_h)]u16 align(64) = undefined;
var s_spi_bus: Ra8IoSpiBus = .{};
var s_epaper_cfg: Ra8EpaperCfg = .{};
var s_display: ?*anyopaque = null;
var s_caps: DisplayCaps = .{};
var s_fb: DisplayFb = .{};

const k_ep_msg_pass = "epaper: PASS\r\n";
const k_ep_msg_fail = "epaper: FAIL\r\n";
const k_ep_msg_no_vcom = "epaper: NO TRUSTED VCOM -- panel left dark\r\n";

fn epCheckerPx(x: u16, y: u16) u16 {
    const cell: u32 = k_ep_cell;
    const sum: u32 = (@as(u32, x) / cell) + (@as(u32, y) / cell);
    return if ((sum & 1) != 0) k_ep_black else k_ep_white;
}

fn epRegionFits(x: u16, y: u16, w: u16, h: u16, pw: u16, ph: u16) bool {
    return (@as(u32, x) + @as(u32, w) <= @as(u32, pw)) and
        (@as(u32, y) + @as(u32, h) <= @as(u32, ph));
}

fn epFlushOk(init_err: c_int, full_err: c_int, part_err: c_int) bool {
    return (init_err == k_ra8_ok) and (full_err == k_ra8_ok) and (part_err == k_ra8_ok);
}

fn epU32ToDec(buf: []u8, val: u32) usize {
    if (val == 0) {
        buf[0] = '0';
        return 1;
    }
    var tmp: [k_ep_dec_digits]u8 = undefined;
    var n: usize = 0;
    var v: u32 = val;
    while (v != 0 and n < k_ep_dec_digits) {
        tmp[n] = @intCast('0' + (v % k_ep_radix));
        v /= k_ep_radix;
        n += 1;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    return n;
}

fn epPanicHalt() noreturn {
    _ = ra8_board_led_on(k_ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn epEmit(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn epBringupCore(out_pclka_hz: *u32) void {
    const bringup_cfg = Ra8BoardBringupCfg{
        .console_baud = k_ep_uart_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
    };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        epPanicHalt();
    }
    out_pclka_hz.* = bringup_out.pclka_hz;
}

fn epBringupPanelBus(pclka_hz: u32) void {
    const pins = ra8_pin_interface_default();
    if (pins.output_init(pins.ctx, k_ep_reset_pin, k_ra8_level_high) != k_ra8_ok) {
        epPanicHalt();
    }
    if (pins.input_init(pins.ctx, k_ep_hrdy_pin, k_ra8_pull_up) != k_ra8_ok) {
        epPanicHalt();
    }

    const spi_cfg = Ra8SpiCfg{
        .baud_hz = k_ep_spi_baud_hz,
        .pclka_hz = pclka_hz,
        .mode = k_ra8_spi_mode_0,
        .lsb_first = false,
        .loopback = false,
    };
    if (ra8_spi_init(k_ep_spi_channel, &spi_cfg) != k_ra8_ok) {
        epPanicHalt();
    }
    if (ra8_io_spi_bus_bind_spi_b(&s_spi_bus, k_ep_spi_channel) != k_ra8_ok) {
        epPanicHalt();
    }

    var ops = Ra8SpiBusOps{};
    if (ra8_io_spi_bus_as_ops(&s_spi_bus, &ops) != k_ra8_ok) {
        epPanicHalt();
    }
    s_epaper_cfg.bus = ops;
    s_epaper_cfg.reset_pin = k_ep_reset_pin;
    s_epaper_cfg.busy_pin = k_ep_hrdy_pin;
    s_epaper_cfg.panel_width = k_ep_panel_w;
    s_epaper_cfg.panel_height = k_ep_panel_h;
    if (ra8_epaper_waveform_cfg_for_lut("M641", &s_epaper_cfg.waveform) != k_ra8_ok) {
        epPanicHalt();
    }
}

fn epVcomGet(ctx: ?*anyopaque, out_mv: *u16) callconv(.c) c_int {
    _ = ctx;
    return ra8_epaper_get_vcom(out_mv);
}

fn epVcomSet(ctx: ?*anyopaque, mv: u16) callconv(.c) c_int {
    _ = ctx;
    return ra8_epaper_set_vcom(mv);
}

fn epCalibrateVcom() bool {
    const cal_cfg = Ra8EpdCalCfg{
        .limits = .{ .min_mv = k_ep_vcom_min_mv, .max_mv = k_ep_vcom_max_mv },
        .panel = .{ .get = epVcomGet, .set = epVcomSet, .ctx = null },
        .store = .{},
        .provisioned_mv = 0,
        .has_provisioned = false,
    };
    var cal = Ra8EpdCalResult{};
    if (fw_epd_cal_resolve(&cal_cfg, &cal) != k_ra8_ok) {
        return false;
    }
    return fw_epd_cal_apply(&cal_cfg, &cal) == k_ra8_ok;
}

fn epPaintChecker() void {
    const px = s_fb.pixels orelse return;
    for (0..s_fb.height_px) |yi| {
        const y: u16 = @intCast(yi);
        const row: usize = yi * @as(usize, s_fb.width_px);
        for (0..s_fb.width_px) |xi| {
            const x: u16 = @intCast(xi);
            px[row + xi] = epCheckerPx(x, y);
        }
    }
}

fn epPaintRegionBlack() void {
    const px = s_fb.pixels orelse return;
    const y_limit: usize = @as(usize, k_ep_box_y) + @as(usize, k_ep_box_h);
    const x_limit: usize = @as(usize, k_ep_box_x) + @as(usize, k_ep_box_w);
    for (k_ep_box_y..y_limit) |y| {
        const row: usize = y * @as(usize, s_fb.width_px);
        for (k_ep_box_x..x_limit) |x| {
            px[row + x] = k_ep_black;
        }
    }
}

fn epReportStage(label: []const u8, dt_ms: u32, pixels: u32) void {
    var line: [k_ep_line_max]u8 = undefined;
    var pos: usize = 0;
    const prefix = "epaper: ";
    const ms_sep = " ms=";
    const px_sep = " px=";
    @memcpy(line[pos .. pos + prefix.len], prefix);
    pos += prefix.len;
    @memcpy(line[pos .. pos + label.len], label);
    pos += label.len;
    @memcpy(line[pos .. pos + ms_sep.len], ms_sep);
    pos += ms_sep.len;
    pos += epU32ToDec(line[pos..], dt_ms);
    @memcpy(line[pos .. pos + px_sep.len], px_sep);
    pos += px_sep.len;
    pos += epU32ToDec(line[pos..], pixels);
    line[pos] = '\r';
    pos += 1;
    line[pos] = '\n';
    pos += 1;
    epEmit(line[0..pos]);
}

fn epReportInit() void {
    var line: [k_ep_line_max]u8 = undefined;
    var pos: usize = 0;
    const prefix = "epaper: init ok panel=";
    @memcpy(line[pos .. pos + prefix.len], prefix);
    pos += prefix.len;
    pos += epU32ToDec(line[pos..], k_ep_panel_w);
    line[pos] = 'x';
    pos += 1;
    pos += epU32ToDec(line[pos..], k_ep_panel_h);
    line[pos] = '\r';
    pos += 1;
    line[pos] = '\n';
    pos += 1;
    epEmit(line[0..pos]);
}

fn epRunRefreshCycle(disp: *const anyopaque, full_err: *c_int, part_err: *c_int) void {
    epPaintChecker();
    const t0_full = ra8_now_ms();
    full_err.* = display_flush(disp, display_full_rect(disp), k_display_refresh_quality);
    epReportStage("full-refresh", ra8_now_ms() - t0_full, @as(u32, k_ep_panel_w) * @as(u32, k_ep_panel_h));

    part_err.* = k_ra8_err_invalid_arg;
    if (epRegionFits(k_ep_box_x, k_ep_box_y, k_ep_box_w, k_ep_box_h, k_ep_panel_w, k_ep_panel_h)) {
        epPaintRegionBlack();
        const box = DisplayRect{
            .x = k_ep_box_x,
            .y = k_ep_box_y,
            .w = k_ep_box_w,
            .h = k_ep_box_h,
        };
        const t0_part = ra8_now_ms();
        part_err.* = display_flush(disp, box, k_display_refresh_fast);
        epReportStage("partial-refresh", ra8_now_ms() - t0_part, @as(u32, k_ep_box_w) * @as(u32, k_ep_box_h));
    }
}

pub fn main() void {
    var pclka_hz: u32 = 0;
    epBringupCore(&pclka_hz);
    ra8_isr_globals_enable();
    ra8_delay_ms(k_ep_powerup_ms);
    epBringupPanelBus(pclka_hz);

    const cfg = DisplayCfg{
        .iface = &k_display_backend_eink_it8951,
        .framebuffer = &s_framebuffer,
        .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
        .width_px = k_ep_panel_w,
        .height_px = k_ep_panel_h,
        .pixfmt = k_display_pixfmt_rgb565,
        .panel_timing = &s_epaper_cfg,
    };

    const init_err = display_init(&cfg, &s_display);
    const disp = s_display orelse {
        epEmit(k_ep_msg_fail);
        epPanicHalt();
    };
    if (init_err != k_ra8_ok or
        display_get_caps(disp, &s_caps) != k_ra8_ok or
        display_get_framebuffer(disp, &s_fb) != k_ra8_ok)
    {
        epEmit(k_ep_msg_fail);
        epPanicHalt();
    }
    epReportInit();

    if (!epCalibrateVcom()) {
        epEmit(k_ep_msg_no_vcom);
        epPanicHalt();
    }

    var full_err: c_int = k_ra8_err_invalid_arg;
    var part_err: c_int = k_ra8_err_invalid_arg;
    epRunRefreshCycle(disp, &full_err, &part_err);

    _ = display_deinit(disp);

    if (!epFlushOk(init_err, full_err, part_err)) {
        epEmit(k_ep_msg_fail);
        epPanicHalt();
    }
    epEmit(k_ep_msg_pass);

    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led_blue);
        ra8_delay_ms(k_ep_heartbeat_ms);
    }
}
