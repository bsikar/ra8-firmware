//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` MRAM flash internal host-test helpers.

pub const maci_log_cap: usize = 32;

pub fn maciCmd8Log() *[maci_log_cap]u8 {
    return @import("../flash.zig").maci_cmd8_log_slot.ptr();
}
pub fn maciCmd8Len() *u32 {
    return @import("../flash.zig").maci_cmd8_len_slot.ptr();
}
pub fn maciCmd16Log() *[maci_log_cap]u16 {
    return @import("../flash.zig").maci_cmd16_log_slot.ptr();
}
pub fn maciCmd16Len() *u32 {
    return @import("../flash.zig").maci_cmd16_len_slot.ptr();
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
