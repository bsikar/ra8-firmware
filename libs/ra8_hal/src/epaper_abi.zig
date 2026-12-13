//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for IT8951 e-paper (`inc/ra8_epaper.h`), replacing
//! `ra8_epaper.c`. Dev-info and geometry helpers stay in `epaper_devinfo_abi.zig`
//! and `epaper_geom_abi.zig`.

const common = @import("abi_common.zig");
const geom = @import("internal/epaper_geom.zig");
const devinfo = @import("internal/epaper_devinfo.zig");
const epaper = @import("internal/epaper.zig");

const tag: [*:0]const u8 = "EPAPER";

extern fn ra8_gpio_write(pin: u16, level: u8) u16;
extern fn ra8_gpio_read(pin: u16, out_level: *u8) u16;
extern fn ra8_delay_ms(ms: u32) void;

const seam = struct {
    extern fn ra8_fake_mmio_wait_eval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) bool;
};

var s_panel: epaper.Panel = .{};

const XferFn = *const fn (?*anyopaque, u8, ?*u8) callconv(.c) u16;

const Hw = struct {
    pub fn xfer8(_: Hw, bus: geom.BusOps, tx: u8, rx: ?*u8) u16 {
        const f: XferFn = @ptrCast(@alignCast(bus.xfer8.?));
        return f(bus.ctx, tx, rx);
    }
    pub fn gpioWrite(_: Hw, pin: u16, level: u8) void {
        _ = ra8_gpio_write(pin, level);
    }
    pub fn gpioRead(_: Hw, pin: u16, out_level: *u8) u16 {
        return ra8_gpio_read(pin, out_level);
    }
    pub fn delayMs(_: Hw, ms: u32) void {
        ra8_delay_ms(ms);
    }
    pub fn pollBusy(_: Hw, busy_pin: u16, iter: u32, cond: bool) bool {
        const port: usize = @intCast(busy_pin >> 8);
        const key: *const volatile anyopaque = @ptrFromInt(epaper.port0_base + port * epaper.port_stride + epaper.off_pcntr2);
        return common.waitEval(key, iter, cond);
    }
    pub fn pollLut(_: Hw, ctx: ?*anyopaque, iter: u32, cond: bool) bool {
        if (!common.hosted) return cond;
        const key: ?*const volatile anyopaque = @ptrCast(ctx);
        return seam.ra8_fake_mmio_wait_eval(key, iter, cond);
    }
    pub fn logInfo(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_info(tag, msg);
    }
    pub fn logWarn(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_warn(tag, msg);
    }
    pub fn logErr(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn ra8_epaper_init(cfg: ?*const geom.Cfg) u16 {
    return epaper.init(Hw{}, &s_panel, cfg);
}

export fn ra8_epaper_dev_info(out_info: ?*devinfo.DevInfo) u16 {
    return epaper.getDevInfo(Hw{}, &s_panel, out_info);
}

export fn ra8_epaper_get_vcom(out_mv: ?*u16) u16 {
    return epaper.getVcom(Hw{}, &s_panel, out_mv);
}

export fn ra8_epaper_set_vcom(mv: u16) u16 {
    return epaper.setVcom(Hw{}, &s_panel, mv);
}

export fn ra8_epaper_vcom_verified() bool {
    return s_panel.vcom_verified;
}

export fn ra8_epaper_load_image(area: ?*const geom.Area, buf: ?[*]const u8, buf_len: usize, pf: u8, endian: u8) u16 {
    return epaper.loadImage(Hw{}, &s_panel, area, buf, buf_len, pf, endian);
}

export fn ra8_epaper_display_area(area: ?*const geom.Area, waveform: u8) u16 {
    return epaper.displayArea(Hw{}, &s_panel, area, waveform);
}

export fn ra8_epaper_sleep() u16 {
    return epaper.sleep(Hw{}, &s_panel);
}
