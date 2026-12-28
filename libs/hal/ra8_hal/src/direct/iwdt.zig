//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_iwdt_* (internal/iwdt.zig, RA8FW-541). Built as its own object in
//! libra8_hal.a (RA8FW-542) so an image links only the units it calls.

const common = @import("../hal_common.zig");
const iwdt = @import("../internal/iwdt.zig");
const val_ok = common.ok;
const val_err_null_ptr = common.err_null_ptr;
const ra8_log_emit_info = common.logInfo;
const ra8_log_emit_error = common.logError;

const iwdt_tag = "IWDT";
pub const iwdt_handler_slot = common.SharedVar(iwdt.Handler, "__ra8_hal_direct_iwdt_iwdt_handler", .{});

/// `ra8_err_t ra8_iwdt_init(void)`. OFS0 starts the counter;
/// there is nothing to program.
pub fn ra8_iwdt_init() u16 {
    ra8_log_emit_info(iwdt_tag, "iwdt_init (OFS0 controls period; auto-start only)");
    return val_ok;
}

/// `void ra8_iwdt_refresh_deferred(void)`.
pub fn ra8_iwdt_refresh_deferred() void {
    iwdt.refresh(iwdt.hardware());
}

/// `ra8_err_t ra8_iwdt_get_status(uint16_t* out_mask)`.
pub fn ra8_iwdt_get_status(out_mask: ?*u16) u16 {
    const out = out_mask orelse {
        ra8_log_emit_error(iwdt_tag, "out_mask must not be nullptr");
        return val_err_null_ptr;
    };
    out.* = iwdt.status(iwdt.hardware());
    return val_ok;
}

/// `ra8_err_t ra8_iwdt_clear_status(void)`.
pub fn ra8_iwdt_clear_status() u16 {
    iwdt.clearStatus(iwdt.hardware(), iwdt.status_all);
    return val_ok;
}

/// `ra8_err_t ra8_iwdt_get_counter(uint16_t* out_counter)`.
pub fn ra8_iwdt_get_counter(out_counter: ?*u16) u16 {
    const out = out_counter orelse {
        ra8_log_emit_error(iwdt_tag, "out_counter must not be nullptr");
        return val_err_null_ptr;
    };
    out.* = iwdt.counter(iwdt.hardware());
    return val_ok;
}

/// `ra8_err_t ra8_iwdt_attach_handler(ra8_iwdt_event_fn_t fn, void* ctx)`.
pub fn ra8_iwdt_attach_handler(func: ?iwdt.EventFn, ctx: ?*anyopaque) u16 {
    iwdt_handler_slot.ptr().* = .{ .func = func, .ctx = ctx };
    return val_ok;
}

/// `void ra8_iwdt_dispatch(void)`: ISR-safe, no logging.
pub fn ra8_iwdt_dispatch() void {
    iwdt.dispatch(iwdt.hardware(), iwdt_handler_slot.ptr().*);
}
