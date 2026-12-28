//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the Clock Frequency Accuracy Measurement Circuit
//! (internal/cac.zig, RA8FW-568). Built as its own object in
//! libra8_hal.a (RA8FW-542).

const common = @import("hal_common.zig");
const cac = @import("internal/cac.zig");

const tag = "CAC";
const block = cac.Block{};

/// `k_ra8_mstp_cac`: (k_ra8_mstp_reg_c << 8) | 0, MSTPC0.
const mstp_cac: u16 = 2 << 8;

/// `ra8_cac_event_fn_t`.
const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u8) callconv(.c) void;

pub const handler_slot = common.SharedVar(?EventFn, "__ra8_hal_cac_handler", null);
pub const handler_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_cac_handler_ctx", null);

/// `ra8_err_t ra8_cac_init(uint16_t upper, uint16_t lower)`.
pub fn ra8_cac_init(upper: u16, lower: u16) u16 {
    const err = common.ra8_mstp_enable(mstp_cac);
    if (err != common.ok) {
        common.logError(tag, "cac_init: mstp enable");
        common.logErrorVal(tag, "Error", err);
        return err;
    }
    block.configure(upper, lower);
    common.logInfo(tag, "cac_init");
    return common.ok;
}

/// `ra8_err_t ra8_cac_measure(uint16_t* out_count)`.
pub fn ra8_cac_measure(out_count: ?*u16) u16 {
    const out = out_count orelse return common.nullPtr(tag, "out_count must not be nullptr");
    out.* = block.measure() catch return common.err_hw_timeout;
    return common.ok;
}

/// `ra8_err_t ra8_cac_deinit(void)`.
pub fn ra8_cac_deinit() u16 {
    block.shutdown();
    handler_slot.ptr().* = null;
    handler_ctx_slot.ptr().* = null;
    return common.ra8_mstp_disable(mstp_cac);
}

/// `ra8_err_t ra8_cac_get_status(uint8_t* out_mask)`.
pub fn ra8_cac_get_status(out_mask: ?*u8) u16 {
    const out = out_mask orelse return common.nullPtr(tag, "out_mask must not be nullptr");
    out.* = block.status();
    return common.ok;
}

/// `ra8_err_t ra8_cac_clear_status(uint8_t mask)`.
pub fn ra8_cac_clear_status(mask: u8) u16 {
    block.clear(mask);
    return common.ok;
}

/// `ra8_err_t ra8_cac_attach_handler(ra8_cac_event_fn_t fn, void* ctx)`.
pub fn ra8_cac_attach_handler(func: ?EventFn, ctx: ?*anyopaque) u16 {
    handler_slot.ptr().* = func;
    handler_ctx_slot.ptr().* = ctx;
    return common.ok;
}

/// `void ra8_cac_dispatch(void)`: acknowledge, then call the handler.
pub fn ra8_cac_dispatch() void {
    const mask = block.takePending();
    if (handler_slot.ptr().*) |f| f(handler_ctx_slot.ptr().*, mask);
}

/// `ra8_err_t ra8_cac_enter_stop(void)`.
pub fn ra8_cac_enter_stop() u16 {
    block.stop();
    return common.ra8_mstp_disable(mstp_cac);
}

/// `ra8_err_t ra8_cac_exit_stop(void)`.
pub fn ra8_cac_exit_stop() u16 {
    return common.ra8_mstp_enable(mstp_cac);
}
