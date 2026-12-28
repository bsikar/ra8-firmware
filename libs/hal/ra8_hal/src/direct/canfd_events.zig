//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_canfd_get_status, ra8_canfd_clear_status,
//! ra8_canfd_attach_handler and ra8_canfd_dispatch (RA8FW-860). Logic lives
//! in internal/canfd_events.zig.

const common = @import("../hal_common.zig");
const ev = @import("../internal/canfd_events.zig");
const tdc = @import("../internal/canfd_tdc.zig");

const tag = "CANFD";

/// Registered event handler callback and context.
pub const handler_slot = common.SharedVar(ev.Handler, "__ra8_hal_direct_canfd_events_handler", .{});

fn chan(channel: u8) ?*volatile ev.Chan {
    if (channel >= tdc.channel_bases.len) return null;
    return @ptrFromInt(tdc.channel_bases[channel]);
}

pub fn ra8_canfd_get_status(channel: u8, out_mask: ?*u32) u16 {
    const out = out_mask orelse return common.nullPtr(tag, "out_mask must not be nullptr");
    const c = chan(channel) orelse return common.nullPtr(tag, "channel out of range");
    out.* = ev.status(c);
    return common.ok;
}

pub fn ra8_canfd_clear_status(channel: u8, mask: u32) u16 {
    const c = chan(channel) orelse return common.nullPtr(tag, "channel out of range");
    ev.clear(c, mask);
    return common.ok;
}

pub fn ra8_canfd_attach_handler(func: ?ev.EventFn, ctx: ?*anyopaque) u16 {
    handler_slot.ptr().* = .{ .func = func, .ctx = ctx };
    return common.ok;
}

pub fn ra8_canfd_dispatch(channel: u8) void {
    const c = chan(channel) orelse return;
    ev.dispatch(c, channel, handler_slot.ptr().*);
}
