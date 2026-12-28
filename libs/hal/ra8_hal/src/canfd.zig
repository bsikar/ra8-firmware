//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_canfd_set_tdc (internal/canfd_tdc.zig, RA8FW-532). Built as its own object in
//! libra8_hal.a (RA8FW-542) so an image links only the units it calls.

const common = @import("hal_common.zig");
const canfd_tdc = @import("internal/canfd_tdc.zig");
const val_ok = common.ok;
const val_err_invalid_arg = common.err_invalid_arg;
const val_err_null_ptr = common.err_null_ptr;
const ra8_log_emit_info = common.logInfo;
const ra8_log_emit_error = common.logError;

/// `Ra8ChmdcMode`.
const chmdc_operation: u32 = 0;
const chmdc_reset: u32 = 1;

const canfd_internal_set_channel_mode = @import("canfd_mode.zig").priv_ra8_canfd_internal_set_channel_mode;

const canfd_tag = "CANFD";

/// `ra8_err_t ra8_canfd_set_tdc(uint8_t channel, const ra8_canfd_tdc_cfg_t* cfg)`
///: read-modify-write CFDCnFDCFG with the channel in
/// CH_RESET, then back to operation. HUM Ch 41 "CFDCnFDCFG" p 2788.
export fn ra8_canfd_set_tdc(channel: u8, cfg: ?*const canfd_tdc.Cfg) u16 {
    const config = cfg orelse {
        ra8_log_emit_error(canfd_tag, "cfg must not be nullptr");
        return val_err_null_ptr;
    };
    const base = canfd_tdc.validate(channel, config) catch |err| switch (err) {
        error.NullCfg => {
            ra8_log_emit_error(canfd_tag, "cfg must not be nullptr");
            return val_err_null_ptr;
        },
        error.ChannelOutOfRange => {
            ra8_log_emit_error(canfd_tag, "channel out of range");
            return val_err_null_ptr;
        },
        error.OffsetTooLarge => return val_err_invalid_arg,
    };
    const reg: *volatile anyopaque = @ptrFromInt(base);
    const reset_err = canfd_internal_set_channel_mode(reg, chmdc_reset);
    if (reset_err != val_ok) return reset_err;
    const fdcfg: *volatile u32 = @ptrFromInt(base + canfd_tdc.off_fdcfg);
    fdcfg.* = canfd_tdc.fdcfgValue(fdcfg.*, config.*);
    const op_err = canfd_internal_set_channel_mode(reg, chmdc_operation);
    if (op_err != val_ok) return op_err;
    ra8_log_emit_info(canfd_tag, "tdc configured");
    return val_ok;
}
