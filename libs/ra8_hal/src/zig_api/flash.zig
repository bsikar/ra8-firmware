//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` MRAM flash internal host-test helpers.

pub const maci_log_cap: usize = 32;

pub extern var g_ra8_flash_maci_cmd8_log: [maci_log_cap]u8;
pub extern var g_ra8_flash_maci_cmd8_len: u32;
pub extern var g_ra8_flash_maci_cmd16_log: [maci_log_cap]u16;
pub extern var g_ra8_flash_maci_cmd16_len: u32;

pub extern fn ra8_flash_internal_maci_log_reset() callconv(.c) void;
const flash_mod = @import("../internal/flash.zig");
const common_mod = @import("../hal_common.zig");
pub fn priv_ra8_flash_internal_wait_buffer_ready_call(limit: u32) callconv(.c) u16 {
    const reg: *volatile u8 = @ptrFromInt(flash_mod.regAddr(flash_mod.off_mrcps));
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (flash_mod.bufferReady(reg.*)) return common_mod.k_ra8_ok;
    }
    return common_mod.k_ra8_err_hw_timeout;
}
pub fn priv_ra8_flash_internal_wait_commit_done_call(limit: u32) callconv(.c) u16 {
    const reg: *volatile u8 = @ptrFromInt(flash_mod.regAddr(flash_mod.off_mrcps));
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (flash_mod.commitDone(reg.*)) return common_mod.k_ra8_ok;
    }
    return common_mod.k_ra8_err_hw_timeout;
}
pub fn priv_ra8_flash_internal_window_allows_pure(addr: usize, len: u32, win_low: usize, win_high: usize) callconv(.c) bool {
    return flash_mod.windowAllows(addr, len, win_low, win_high);
}
