//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for IT8951 e-paper. Dev-info and geometry helpers stay in `epaper_devinfo.zig`
//! and `epaper_geom.zig`.

const common = @import("hal_common.zig");
const geom = @import("internal/epaper_geom.zig");
const devinfo = @import("internal/epaper_devinfo.zig");
const epaper = @import("internal/epaper.zig");

const tag: [:0]const u8 = "EPAPER";

const ra8_gpio_write = @import("direct/gpio_pins.zig").ra8_gpio_write;
const ra8_gpio_read = @import("direct/gpio_pins.zig").ra8_gpio_read;
extern fn ra8_delay_ms(ms: u32) void;

pub const panel_slot = common.SharedVar(epaper.Panel, "__ra8_hal_epaper_panel", .{});

const Hw = struct {
    pub fn xfer8(_: Hw, bus: geom.BusOps, tx: u8, rx: ?*u8) u16 {
        const xfer = bus.xfer8 orelse return common.err_null_ptr;
        return xfer(bus.ctx, tx, rx);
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
        return common.waitEval(key, iter, cond);
    }
    pub const logInfo = common.Log(tag).logInfo;
    pub const logWarn = common.Log(tag).logWarn;
    pub fn logErr(_: Hw, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
};

pub fn ra8_epaper_init(cfg: ?*const geom.Cfg) u16 {
    return epaper.init(Hw{}, &panel_slot.ptr().*, cfg);
}

pub fn ra8_epaper_dev_info(out_info: ?*devinfo.DevInfo) u16 {
    return epaper.getDevInfo(Hw{}, &panel_slot.ptr().*, out_info);
}

pub fn ra8_epaper_get_vcom(out_mv: ?*u16) u16 {
    return epaper.getVcom(Hw{}, &panel_slot.ptr().*, out_mv);
}

pub fn ra8_epaper_set_vcom(mv: u16) u16 {
    return epaper.setVcom(Hw{}, &panel_slot.ptr().*, mv);
}

pub fn ra8_epaper_vcom_verified() bool {
    return panel_slot.ptr().*.vcom_verified;
}

pub fn ra8_epaper_load_image(area: ?*const geom.Area, buf: ?[*]const u8, buf_len: usize, pf: u8, endian: u8) u16 {
    return epaper.loadImage(Hw{}, &panel_slot.ptr().*, area, buf, buf_len, pf, endian);
}

pub fn ra8_epaper_display_area(area: ?*const geom.Area, waveform: u8) u16 {
    return epaper.displayArea(Hw{}, &panel_slot.ptr().*, area, waveform);
}

pub fn ra8_epaper_sleep() u16 {
    return epaper.sleep(Hw{}, &panel_slot.ptr().*);
}
