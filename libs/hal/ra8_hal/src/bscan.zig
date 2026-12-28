//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_bscan_* (internal/bscan.zig, RA8FW-551). Built as
//! its own object in libra8_hal.a (RA8FW-542) so an image links only the
//! units it calls.

const common = @import("hal_common.zig");
const bscan = @import("internal/bscan.zig");
const val_ok = common.ok;
const val_err_invalid_arg = common.err_invalid_arg;
const val_err_not_initialized = common.err_not_initialized;
const val_err_null_ptr = common.err_null_ptr;
const ra8_log_emit_info = common.logInfo;
const ra8_log_emit_info_val = common.logInfoVal;
const ra8_log_emit_error = common.logError;

const tag = "BSCAN";
pub const state_slot = common.SharedVar(bscan.State, "__ra8_hal_bscan_state", .{});

fn code(err: bscan.Error) u16 {
    return switch (err) {
        error.NotInitialized => val_err_not_initialized,
        error.InvalidArg => val_err_invalid_arg,
    };
}

/// `ra8_err_t ra8_bscan_init(void)`.
pub fn ra8_bscan_init() u16 {
    state_slot.ptr().*.init();
    ra8_log_emit_info(tag, "bscan init");
    return val_ok;
}

/// `ra8_err_t ra8_bscan_deinit(void)`.
pub fn ra8_bscan_deinit() u16 {
    state_slot.ptr().*.deinit();
    return val_ok;
}

/// `ra8_err_t ra8_bscan_get_idcode(uint32_t* out)`.
pub fn ra8_bscan_get_idcode(out: ?*u32) u16 {
    const dst = out orelse {
        ra8_log_emit_error(tag, "out must not be nullptr");
        return val_err_null_ptr;
    };
    dst.* = state_slot.ptr().*.idcode() catch |err| return code(err);
    return val_ok;
}

/// `ra8_err_t ra8_bscan_get_status(ra8_bscan_status_t* out)`.
pub fn ra8_bscan_get_status(out: ?*bscan.Status) u16 {
    const dst = out orelse {
        ra8_log_emit_error(tag, "out must not be nullptr");
        return val_err_null_ptr;
    };
    dst.* = state_slot.ptr().*.status();
    return val_ok;
}

/// `ra8_err_t ra8_bscan_clear_status(uint32_t mask)`.
pub fn ra8_bscan_clear_status(mask: u32) u16 {
    state_slot.ptr().*.clear(mask) catch |err| return code(err);
    return val_ok;
}

/// `ra8_err_t ra8_bscan_set_instruction(Ra8BscanInstr instr)`.
pub fn ra8_bscan_set_instruction(instr: u8) u16 {
    state_slot.ptr().*.setInstruction(instr) catch |err| return code(err);
    ra8_log_emit_info_val(tag, "set instruction", instr);
    return val_ok;
}
