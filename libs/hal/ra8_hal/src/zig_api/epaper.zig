//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` IT8951 e-paper panel driver.

const hal_common = @import("../hal_common.zig");
const devinfo_mod = @import("../internal/epaper_devinfo.zig");
const geom_mod = @import("../internal/epaper_geom.zig");

pub const wf_init: u8 = 0;
pub const wf_du: u8 = 1;
pub const wf_gc16: u8 = 2;
pub const wf_a2: u8 = 3;

pub const pf_1bpp: u8 = geom_mod.pf_1bpp;
pub const pf_2bpp: u8 = geom_mod.pf_2bpp;
pub const pf_4bpp: u8 = geom_mod.pf_4bpp;
pub const pf_8bpp: u8 = geom_mod.pf_8bpp;

pub const align_1bpp_px: u16 = @intCast(geom_mod.align_1bpp_px);
pub const wf_mode_max: u16 = geom_mod.wf_mode_max;
pub const ver_chars: u8 = devinfo_mod.ver_chars;

pub const endian_little: u8 = 0;
pub const endian_big: u8 = 1;

pub const Area = geom_mod.Area;
pub const Waveform = geom_mod.Waveform;
pub const BusOps = extern struct {
    xfer8: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};
pub const Cfg = extern struct {
    bus: BusOps = .{},
    waveform: Waveform = .{ .init = 0, .du = 0, .gc16 = 0, .a2 = 0 },
    reset_pin: u16 = 0,
    busy_pin: u16 = 0,
    panel_width: u16 = 0,
    panel_height: u16 = 0,
};
pub const DevInfo = devinfo_mod.DevInfo;
pub const InfoHead = geom_mod.InfoHead;

pub inline fn ra8_epaper_init(_p0: ?*const Cfg) u16 {
    const target = @import("../epaper.zig").ra8_epaper_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_epaper_bits_per_pixel(pf: u8) u8 {
    return @import("../direct.zig").ra8_epaper_bits_per_pixel(pf);
}
pub inline fn ra8_epaper_image_bytes(area: ?*const Area, pf: u8, out_bytes: ?*usize) u16 {
    return @import("../direct.zig").ra8_epaper_image_bytes(area, pf, out_bytes);
}
pub inline fn ra8_epaper_area_is_aligned(area: ?*const Area, pf: u8) bool {
    return @import("../direct.zig").ra8_epaper_area_is_aligned(area, pf);
}
pub inline fn ra8_epaper_align_area(area: ?*Area, pf: u8, panel_width: u16) u16 {
    return @import("../direct.zig").ra8_epaper_align_area(area, pf, panel_width);
}
pub inline fn ra8_epaper_waveform_cfg_for_lut(lut_version: ?[*:0]const u8, out_cfg: ?*Waveform) u16 {
    return @import("../direct.zig").ra8_epaper_waveform_cfg_for_lut(lut_version, out_cfg);
}
pub inline fn ra8_epaper_validate_cfg(cfg: ?*const Cfg) u16 {
    return @import("../direct.zig").ra8_epaper_validate_cfg(cfg);
}
pub inline fn ra8_epaper_geometry_agrees(info: ?*const DevInfo, cfg: ?*const Cfg) bool {
    return @import("../direct.zig").ra8_epaper_geometry_agrees(info, cfg);
}
pub inline fn ra8_epaper_dev_info(_p0: ?*DevInfo) u16 {
    const target = @import("../epaper.zig").ra8_epaper_dev_info;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
const devinfo_unit = @import("../epaper_devinfo.zig");
pub const ra8_epaper_decode_dev_info = devinfo_unit.ra8_epaper_decode_dev_info;
pub inline fn ra8_epaper_get_vcom(_p0: ?*u16) u16 {
    const target = @import("../epaper.zig").ra8_epaper_get_vcom;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_epaper_set_vcom(_p0: u16) u16 {
    const target = @import("../epaper.zig").ra8_epaper_set_vcom;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_epaper_vcom_verified() bool {
    const target = @import("../epaper.zig").ra8_epaper_vcom_verified;
    return hal_common.coerceRet(bool, target());
}
pub inline fn ra8_epaper_load_image(_p0: ?*const Area, _p1: ?[*]const u8, _p2: usize, _p3: u8, _p4: u8) u16 {
    const target = @import("../epaper.zig").ra8_epaper_load_image;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_epaper_display_area(_p0: ?*const Area, _p1: u8) u16 {
    const target = @import("../epaper.zig").ra8_epaper_display_area;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_epaper_sleep() u16 {
    const target = @import("../epaper.zig").ra8_epaper_sleep;
    return hal_common.coerceRet(u16, target());
}
