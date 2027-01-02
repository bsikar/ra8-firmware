//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` MRAM flash internal host-test helpers.

pub const maci_log_cap: usize = 32;

pub fn maciCmd8Log() *[maci_log_cap]u8 {
    return &@import("../flash.zig").maci_cmd8_log;
}
pub fn maciCmd8Len() *u32 {
    return &@import("../flash.zig").maci_cmd8_len;
}
pub fn maciCmd16Log() *[maci_log_cap]u16 {
    return &@import("../flash.zig").maci_cmd16_log;
}
pub fn maciCmd16Len() *u32 {
    return &@import("../flash.zig").maci_cmd16_len;
}

pub inline fn ra8_flash_internal_maci_log_reset() void {
    const target = @import("../flash.zig").maciLogReset;
    target();
}
const flash_mod = @import("../internal/flash.zig");
const common_mod = @import("../hal_common.zig");
pub fn waitBufferReadyCall(limit: u32) u16 {
    const reg: *volatile u8 = @ptrFromInt(flash_mod.regAddr(flash_mod.off_mrcps));
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (flash_mod.bufferReady(reg.*)) return common_mod.ok;
    }
    return common_mod.err_hw_timeout;
}
pub fn waitCommitDoneCall(limit: u32) u16 {
    const reg: *volatile u8 = @ptrFromInt(flash_mod.regAddr(flash_mod.off_mrcps));
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (flash_mod.commitDone(reg.*)) return common_mod.ok;
    }
    return common_mod.err_hw_timeout;
}
pub const windowAllowsPure = flash_mod.windowAllows;

const flash_unit = @import("../flash.zig");
const flash_ctl_unit = @import("../flash_ctl.zig");
const flash_irq_unit = @import("../flash_irq.zig");

pub const Cfg = flash_mod.Cfg;
pub const StatusExt = flash_mod.StatusExt;
const flash_irq_mod = @import("../internal/flash_irq.zig");
pub const IrqStatus = flash_irq_mod.Status;
pub const IrqEvent = flash_irq_mod.Event;
pub const Callback = *const fn (ev: *const IrqEvent) void;

pub const open = @import("../flash.zig").ra8_flash_init;
pub const close = @import("../flash.zig").ra8_flash_deinit;
pub const init = flash_unit.ra8_flash_init;
pub const deinit = flash_unit.ra8_flash_deinit;
pub const getStatus = flash_unit.ra8_flash_get_status;
pub const getExtendedStatus = flash_unit.ra8_flash_get_extended_status;
pub const clearStatus = flash_unit.ra8_flash_clear_status;
pub const setRwwDisable = flash_unit.ra8_flash_set_rww_disable;
pub const writeBlock = flash_unit.ra8_flash_write_block;
pub const eraseBlock = flash_unit.ra8_flash_erase_block;
pub const blockProtectSet = flash_unit.ra8_flash_block_protect_set;
pub const enterPeMode = flash_unit.ra8_flash_enter_pe_mode;
pub const exitPeMode = flash_unit.ra8_flash_exit_pe_mode;
pub const suspendOp = flash_unit.ra8_flash_suspend;
pub const resumeOp = flash_unit.ra8_flash_resume;
pub const lockSet = flash_unit.ra8_flash_lock_set;
pub const forceStop = flash_unit.ra8_flash_force_stop;
pub const reset = flash_unit.ra8_flash_reset;
pub const arcIncrement = flash_unit.ra8_flash_arc_increment;
pub const arcRead = flash_unit.ra8_flash_arc_read;
pub const setStartupArea = flash_unit.ra8_flash_set_startup_area;
pub const getStartupArea = flash_unit.ra8_flash_get_startup_area;
pub const configSetWrite = flash_unit.ra8_flash_config_set_write;
pub const extraMramWrite = flash_unit.ra8_flash_extra_mram_write;
pub const extraMramErase = flash_unit.ra8_flash_extra_mram_erase;
pub const zeroizeHuk = flash_ctl_unit.ra8_flash_zeroize_huk;
pub const setSecurityAttribution = flash_ctl_unit.ra8_flash_set_security_attribution;
pub const setEccEncoderEnable = flash_ctl_unit.ra8_flash_set_ecc_encoder_enable;
pub const setEccDecoderEnable = flash_ctl_unit.ra8_flash_set_ecc_decoder_enable;
pub const getEccErrorAddr = flash_ctl_unit.ra8_flash_get_ecc_error_addr;
pub const getProgramErrorAddr = flash_ctl_unit.ra8_flash_get_program_error_addr;
pub const setUpdateTransfer = flash_ctl_unit.ra8_flash_set_update_transfer;
pub const getUpdateStatus = flash_ctl_unit.ra8_flash_get_update_status;
pub const msuinitrKick = flash_ctl_unit.ra8_flash_msuinitr_kick;
pub const updateClockFreq = flash_ctl_unit.ra8_flash_update_clock_freq;
pub const setIrqEnable = flash_irq_unit.ra8_flash_set_irq_enable;
pub const callbackSet = flash_irq_unit.ra8_flash_callback_set;
pub const dispatchIsr = flash_irq_unit.ra8_flash_dispatch_isr;
pub const setWindow = flash_irq_unit.ra8_flash_set_window;
pub const erase = flash_irq_unit.ra8_flash_erase;
pub const write = flash_irq_unit.ra8_flash_write;
pub const blankCheck = flash_irq_unit.ra8_flash_blank_check;
pub const status = flash_irq_unit.ra8_flash_status;

pub const IsrEvent = @import("../internal/flash_irq.zig").Event;
pub const IsrStatus = @import("../internal/flash_irq.zig").Status;
