//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_mfwd_* (internal/eth_mfwd.zig, RA8FW-552).
//! Built as its own object in libra8_hal.a (RA8FW-542) so an image links
//! only the units it calls.

const common = @import("hal_common.zig");
const mfwd = @import("internal/eth_mfwd.zig");
const val_ok = common.ok;
const val_err_invalid_arg = common.err_invalid_arg;
const val_err_null_ptr = common.err_null_ptr;
const ra8_log_emit_info = common.logInfo;
const ra8_log_emit_error = common.logError;
const ra8_log_emit_error_val = common.logErrorVal;

/// `Ra8Mstp` k_ra8_mstp_eswm: (k_ra8_mstp_reg_c << 8) | 30.
const mstp_eswm: u16 = (2 << 8) | 30;

/// `ra8_eth_mfwd_event_fn_t`.
const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

const tag = "ETHMFW";
const window: mfwd.Window = .{};

pub const handler_fn_slot = common.SharedVar(?EventFn, "__ra8_hal_eth_mfwd_handler_fn", null);
pub const handler_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_eth_mfwd_handler_ctx", null);

/// `ra8_err_t ra8_eth_mfwd_init(void)`.
pub fn ra8_eth_mfwd_init() u16 {
    const err = common.ra8_mstp_enable(mstp_eswm);
    if (err != val_ok) {
        ra8_log_emit_error(tag, "mfwd_init: mstp enable");
        ra8_log_emit_error_val(tag, "Error", err);
        return err;
    }
    mfwd.reset(window);
    ra8_log_emit_info(tag, "mfwd_init");
    return val_ok;
}

/// `ra8_err_t ra8_eth_mfwd_deinit(void)`.
pub fn ra8_eth_mfwd_deinit() u16 {
    mfwd.quiesce(window);
    handler_fn_slot.ptr().* = null;
    handler_ctx_slot.ptr().* = null;
    return common.ra8_mstp_disable(mstp_eswm);
}

/// `ra8_err_t ra8_eth_mfwd_get_status(uint32_t* out_mask)`.
pub fn ra8_eth_mfwd_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        ra8_log_emit_error(tag, "out_mask must not be nullptr");
        return val_err_null_ptr;
    };
    out.* = mfwd.status(window);
    return val_ok;
}

/// `ra8_err_t ra8_eth_mfwd_clear_status(uint32_t mask)`.
pub fn ra8_eth_mfwd_clear_status(mask: u32) u16 {
    mfwd.clearStatus(window, mask);
    return val_ok;
}

/// `ra8_err_t ra8_eth_mfwd_attach_handler(ra8_eth_mfwd_event_fn_t fn, void* ctx)`.
pub fn ra8_eth_mfwd_attach_handler(func: ?EventFn, ctx: ?*anyopaque) u16 {
    handler_fn_slot.ptr().* = func;
    handler_ctx_slot.ptr().* = ctx;
    return val_ok;
}

/// `void ra8_eth_mfwd_dispatch(void)`: ISR-safe; latches the handler, clears
/// STS through ICLR, then calls it with what was pending.
pub fn ra8_eth_mfwd_dispatch() void {
    const func = handler_fn_slot.ptr().*;
    const ctx = handler_ctx_slot.ptr().*;
    const mask = mfwd.takeStatus(window);
    if (func) |f| f(ctx, mask);
}

/// `ra8_err_t ra8_eth_mfwd_enter_stop(void)`.
pub fn ra8_eth_mfwd_enter_stop() u16 {
    window.reg(mfwd.off_ctrl).* = 0;
    return common.ra8_mstp_disable(mstp_eswm);
}

/// `ra8_err_t ra8_eth_mfwd_exit_stop(void)`.
pub fn ra8_eth_mfwd_exit_stop() u16 {
    return common.ra8_mstp_enable(mstp_eswm);
}

/// `ra8_err_t ra8_eth_mfwd_set_forwarding_masks(const uint8_t port_masks[3])`.
pub fn ra8_eth_mfwd_set_forwarding_masks(port_masks: ?*const [mfwd.port_count]u8) u16 {
    const masks = port_masks orelse {
        ra8_log_emit_error(tag, "set_forwarding_masks: null arg");
        return val_err_null_ptr;
    };
    mfwd.setForwardingMasks(window, masks);
    return val_ok;
}

/// `ra8_err_t ra8_eth_mfwd_route_queue(uint8_t port, uint8_t queue_index)`.
pub fn ra8_eth_mfwd_route_queue(port: u8, queue_index: u8) u16 {
    mfwd.routeQueue(window, port, queue_index) catch {
        ra8_log_emit_error(tag, "mfwd_route_queue: invalid port or queue");
        return val_err_invalid_arg;
    };
    return val_ok;
}
