//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for MRAM flash, xSPI, SDCard, and SDRAMC.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const direct = @import("../direct.zig");
const root = @import("../ra8_hal.zig");
const flash = root.flash;
pub inline fn ra8_sdcard_init(_p0: ?*const anyopaque) Err {
    const target = @import("../sdcard.zig").ra8_sdcard_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sdcard_read_blocks(_p0: u32, _p1: ?[*]u8, _p2: u32) Err {
    const target = @import("../sdcard.zig").ra8_sdcard_read_blocks;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_sdcard_write_blocks(_p0: u32, _p1: ?[*]const u8, _p2: u32) Err {
    const target = @import("../sdcard.zig").ra8_sdcard_write_blocks;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_sdcard_get_capacity(_p0: ?*u32) Err {
    const target = @import("../sdcard.zig").ra8_sdcard_get_capacity;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_init(_p0: ?*const anyopaque) Err {
    const target = @import("../flash.zig").ra8_flash_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_extra_mram_write(_p0: u32, _p1: ?[*]const u8, _p2: u32) Err {
    const target = @import("../flash.zig").ra8_flash_extra_mram_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_flash_arc_read(_p0: u8, _p1: ?*u32) Err {
    const target = @import("../flash.zig").ra8_flash_arc_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_arc_increment(_p0: u8) Err {
    const target = @import("../flash.zig").ra8_flash_arc_increment;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_open(cfg: ?*const anyopaque) Err {
    return direct.ra8_flash_open(cfg);
}
pub inline fn ra8_flash_set_window(_p0: usize, _p1: usize) Err {
    const target = @import("../flash_irq.zig").ra8_flash_set_window;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_write_block(_p0: u32, _p1: ?[*]const u8, _p2: u32, _p3: u8) Err {
    const target = @import("../flash.zig").ra8_flash_write_block;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_sdramc_init() Err {
    return direct.ra8_sdramc_init();
}
pub inline fn ra8_xspi_init(_p0: u8, _p1: u32) Err {
    const target = @import("../direct/xspi_init.zig").ra8_xspi_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_xspi_flash_read(instance: u8, flash_off: u32, dst: ?[*]u8, len: u32) Err {
    return direct.ra8_xspi_flash_read(instance, flash_off, dst, len);
}
pub inline fn ra8_xspi_flash_program(instance: u8, flash_off: u32, data: ?[*]const u8, len: u32) Err {
    return direct.ra8_xspi_flash_program(instance, flash_off, data, len);
}
pub inline fn ra8_xspi_flash_erase_sector(instance: u8, flash_off: u32) Err {
    return direct.ra8_xspi_flash_erase_sector(instance, flash_off);
}
pub inline fn ra8_xspi_software_reset(instance: u8, cmd_bytes: u8) Err {
    return direct.ra8_xspi_software_reset(instance, cmd_bytes);
}
pub inline fn ra8_xspi_flash_read_id(instance: u8, out_id: *u32) Err {
    return direct.ra8_xspi_flash_read_id(instance, out_id);
}
pub inline fn ra8_xspi_get_status(_p0: u8, _p1: ?*u32) Err {
    const target = @import("../direct/xspi_events.zig").ra8_xspi_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_blank_check(_p0: usize, _p1: u32, _p2: ?*anyopaque) Err {
    const target = @import("../flash_irq.zig").ra8_flash_blank_check;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_flash_block_protect_set(_p0: u8, _p1: bool, _p2: bool) Err {
    const target = @import("../flash.zig").ra8_flash_block_protect_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_flash_callback_set(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../flash_irq.zig").ra8_flash_callback_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_clear_status(_p0: u8) Err {
    const target = @import("../flash.zig").ra8_flash_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_config_set_write(_p0: u32, _p1: ?*const anyopaque) Err {
    const target = @import("../flash.zig").ra8_flash_config_set_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_deinit() Err {
    const target = @import("../flash.zig").ra8_flash_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_flash_dispatch_isr() u32 {
    const target = @import("../flash_irq.zig").ra8_flash_dispatch_isr;
    return hal_common.coerceRet(u32, target());
}
pub inline fn ra8_flash_enter_pe_mode() Err {
    const target = @import("../flash.zig").ra8_flash_enter_pe_mode;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_flash_erase(_p0: usize, _p1: u32) Err {
    const target = @import("../flash_irq.zig").ra8_flash_erase;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_erase_block(_p0: u32, _p1: u8) Err {
    const target = @import("../flash.zig").ra8_flash_erase_block;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_exit_pe_mode() Err {
    const target = @import("../flash.zig").ra8_flash_exit_pe_mode;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_flash_extra_mram_erase(_p0: u32) Err {
    const target = @import("../flash.zig").ra8_flash_extra_mram_erase;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_force_stop() Err {
    const target = @import("../flash.zig").ra8_flash_force_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_flash_get_ecc_error_addr(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*anyopaque, _p3: ?*anyopaque) Err {
    const target = @import("../flash_ctl.zig").ra8_flash_get_ecc_error_addr;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_flash_get_extended_status(_p0: ?*anyopaque) Err {
    const target = @import("../flash.zig").ra8_flash_get_extended_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_get_program_error_addr(_p0: ?*anyopaque) Err {
    const target = @import("../flash_ctl.zig").ra8_flash_get_program_error_addr;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_get_startup_area(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../flash.zig").ra8_flash_get_startup_area;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../flash.zig").ra8_flash_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_get_update_status(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*anyopaque) Err {
    const target = @import("../flash_ctl.zig").ra8_flash_get_update_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_flash_msuinitr_kick() Err {
    const target = @import("../flash_ctl.zig").ra8_flash_msuinitr_kick;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_flash_reset() Err {
    const target = @import("../flash.zig").ra8_flash_reset;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_flash_resume() Err {
    const target = @import("../flash.zig").ra8_flash_resume;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_flash_set_ecc_decoder_enable(_p0: bool) Err {
    const target = @import("../flash_ctl.zig").ra8_flash_set_ecc_decoder_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_set_ecc_encoder_enable(_p0: bool) Err {
    const target = @import("../flash_ctl.zig").ra8_flash_set_ecc_encoder_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_set_rww_disable(_p0: bool) Err {
    const target = @import("../flash.zig").ra8_flash_set_rww_disable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_set_security_attribution(_p0: u16) Err {
    const target = @import("../flash_ctl.zig").ra8_flash_set_security_attribution;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_set_startup_area(_p0: u8, _p1: bool) Err {
    const target = @import("../flash.zig").ra8_flash_set_startup_area;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_set_update_transfer(_p0: u8) Err {
    const target = @import("../flash_ctl.zig").ra8_flash_set_update_transfer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_flash_suspend() Err {
    const target = @import("../flash.zig").ra8_flash_suspend;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_flash_update_clock_freq(_p0: u16, _p1: u8) Err {
    const target = @import("../flash_ctl.zig").ra8_flash_update_clock_freq;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_flash_write(_p0: usize, _p1: ?*const anyopaque, _p2: u32) Err {
    const target = @import("../flash_irq.zig").ra8_flash_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_flash_zeroize_huk() Err {
    const target = @import("../flash_ctl.zig").ra8_flash_zeroize_huk;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_sdcard_deinit() Err {
    const target = @import("../sdcard.zig").ra8_sdcard_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_sdcard_get_type(_p0: ?*anyopaque) Err {
    const target = @import("../sdcard.zig").ra8_sdcard_get_type;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
