//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_coma_* (internal/eth_coma.zig, RA8FW-550).
//! Built as its own object in libra8_hal.a (RA8FW-542) so an image links
//! only the units it calls.

const common = @import("hal_common.zig");
const coma = @import("internal/eth_coma.zig");
const val_ok = common.ok;
const val_err_hw_timeout = common.err_hw_timeout;
const val_err_null_ptr = common.err_null_ptr;
const ra8_log_emit_info = common.logInfo;
const ra8_log_emit_error = common.logError;
const ra8_log_emit_error_val = common.logErrorVal;

/// `Ra8Mstp` k_ra8_mstp_eswm: (k_ra8_mstp_reg_c << 8) | 30.
const mstp_eswm: u16 = (2 << 8) | 30;

/// `ra8_eth_coma_event_fn_t`.
const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

const tag = "ETHCMA";
const HostEval = struct {
    pub fn eval(_: HostEval, reg: *const volatile anyopaque, iter: u32, cond: bool) bool {
        return common.waitEval(reg, iter, cond);
    }
};
const window: coma.Window = .{ .delay_iters = if (common.hosted) 0 else 3_000_000 };

pub const handler_fn_slot = common.SharedVar(?EventFn, "__ra8_hal_eth_coma_handler_fn", null);
pub const handler_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_eth_coma_handler_ctx", null);

/// `ra8_err_t ra8_eth_coma_init(void)`.
pub fn ra8_eth_coma_init() u16 {
    const err = common.ra8_mstp_enable(mstp_eswm);
    if (err != val_ok) {
        ra8_log_emit_error(tag, "coma_init: mstp enable");
        ra8_log_emit_error_val(tag, "Error", err);
        return err;
    }
    coma.reset(window);
    ra8_log_emit_info(tag, "coma_init");
    return val_ok;
}

/// `ra8_err_t ra8_eth_coma_deinit(void)`.
pub fn ra8_eth_coma_deinit() u16 {
    coma.quiesce(window);
    handler_fn_slot.ptr().* = null;
    handler_ctx_slot.ptr().* = null;
    return common.ra8_mstp_disable(mstp_eswm);
}

/// `ra8_err_t ra8_eth_coma_bringup(void)`.
pub fn ra8_eth_coma_bringup() u16 {
    coma.bringupEval(window, HostEval{}) catch {
        ra8_log_emit_error(tag, "coma_bringup: CABPIRM.BPR timeout");
        return val_err_hw_timeout;
    };
    ra8_log_emit_info(tag, "coma_bringup");
    return val_ok;
}

/// `ra8_err_t ra8_eth_coma_get_status(uint32_t* out_mask)`.
pub fn ra8_eth_coma_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        ra8_log_emit_error(tag, "out_mask must not be nullptr");
        return val_err_null_ptr;
    };
    out.* = coma.status(window);
    return val_ok;
}

/// `ra8_err_t ra8_eth_coma_clear_status(uint32_t mask)`.
pub fn ra8_eth_coma_clear_status(mask: u32) u16 {
    coma.clearStatus(window, mask);
    return val_ok;
}

/// `ra8_err_t ra8_eth_coma_attach_handler(ra8_eth_coma_event_fn_t fn, void* ctx)`.
pub fn ra8_eth_coma_attach_handler(func: ?EventFn, ctx: ?*anyopaque) u16 {
    handler_fn_slot.ptr().* = func;
    handler_ctx_slot.ptr().* = ctx;
    return val_ok;
}

/// `void ra8_eth_coma_dispatch(void)`: ISR-safe; latches the handler before
/// clearing so a concurrent attach sees a consistent pair.
pub fn ra8_eth_coma_dispatch() void {
    const func = handler_fn_slot.ptr().*;
    const ctx = handler_ctx_slot.ptr().*;
    const mask = coma.takeStatus(window);
    if (func) |f| f(ctx, mask);
}

/// `ra8_err_t ra8_eth_coma_enter_stop(void)`.
pub fn ra8_eth_coma_enter_stop() u16 {
    window.reg(coma.off_ctrl).* = 0;
    return common.ra8_mstp_disable(mstp_eswm);
}

/// `ra8_err_t ra8_eth_coma_exit_stop(void)`.
pub fn ra8_eth_coma_exit_stop() u16 {
    return common.ra8_mstp_enable(mstp_eswm);
}
