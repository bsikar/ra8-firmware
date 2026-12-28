//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_rtc deinit, IRQ enable, status, handler attach and dispatch
//! (RA8FW-852). Logic lives in internal/rtc_events.zig.

const common = @import("hal_common.zig");
const ev = @import("internal/rtc_events.zig");

const tag = "RTC";
/// `k_ra8_rtc_base_addr`; RCR1 +0x22, RCR2 +0x24.
const rtc_base: usize = 0x40202000;

pub const handler_slot = common.SharedVar(ev.Handler, "__ra8_hal_rtc_events_handler", .{});

fn rcr1() *volatile u8 {
    return @ptrFromInt(rtc_base + 0x22);
}

fn rcr2() *volatile u8 {
    return @ptrFromInt(rtc_base + 0x24);
}

pub fn ra8_rtc_deinit() u16 {
    ev.deinit(rcr1(), rcr2(), &handler_slot.ptr().*);
    return common.ok;
}

pub fn ra8_rtc_set_irq_enable(mask: u8) u16 {
    ev.setIrqEnable(rcr1(), mask);
    return common.ok;
}

pub fn ra8_rtc_get_status(out_mask: ?*u8) u16 {
    const out = out_mask orelse {
        common.logError(tag, "out_mask must not be nullptr");
        return common.err_null_ptr;
    };
    out.* = ev.status(rcr1());
    return common.ok;
}

pub fn ra8_rtc_clear_status(mask: u8) u16 {
    ev.clearStatus(rcr1(), mask);
    return common.ok;
}

pub fn ra8_rtc_attach_handler(func: ?ev.EventFn, ctx: ?*anyopaque) u16 {
    handler_slot.ptr().* = .{ .func = func, .ctx = ctx };
    return common.ok;
}

pub fn ra8_rtc_dispatch() void {
    ev.dispatch(rcr1(), &handler_slot.ptr().*);
}
