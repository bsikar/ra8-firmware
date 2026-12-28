//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_mipi_dsi_attach_handler and the MIPI DSI dispatch ISRs
//!, RA8FW-658, replacing that block of
//! ra8_mipi_dsi_dispatch. The callback and pending-RX globals stay in
//! mipi_dsi_lifecycle.zig (RA8FW-645), where init/deinit reset them.

const common = @import("../hal_common.zig");
const dp = @import("../internal/mipi_dsi_dispatch.zig");

const tag = "MIPI_DSI";
const base_addr: usize = 0x40346000;

/// `ra8_mipi_dsi_event_fn_t`; the event enum is 1 byte under -fshort-enums.
const EventFn = *const fn (ctx: ?*anyopaque, event: u8, mask: u32) callconv(.c) void;

inline fn ra8_mipi_dsi_event_fn_ptr() *?*const anyopaque {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_event_fn_slot.ptr()));
}
inline fn ra8_mipi_dsi_event_ctx_ptr() *?*anyopaque {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_event_ctx_slot.ptr()));
}
inline fn ra8_mipi_dsi_pending_rx_buffer_ptr() *?[*]u8 {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_pending_rx_buffer_slot.ptr()));
}
inline fn ra8_mipi_dsi_pending_rx_len_ptr() *u16 {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_pending_rx_len_slot.ptr()));
}

const Dsi = struct {
    pub const read32 = common.FixedMmio(base_addr).read32;
    pub const write32 = common.FixedMmio(base_addr).write32;
    pub const err = common.Log(tag).err;
    /// internal_ra8_mipi_dsi_call_user: snapshot fn and ctx, call if set.
    pub fn notify(_: Dsi, event: u8, mask: u32) void {
        const raw = @atomicLoad(?*const anyopaque, &ra8_mipi_dsi_event_fn_ptr().*, .monotonic);
        const ctx = ra8_mipi_dsi_event_ctx_ptr().*;
        if (raw) |p| {
            const f: EventFn = @ptrCast(@alignCast(p));
            f(ctx, event, mask);
        }
    }
};

const dsi = Dsi{};

fn pending() dp.PendingRx {
    return .{ .buffer = &ra8_mipi_dsi_pending_rx_buffer_ptr().*, .len = &ra8_mipi_dsi_pending_rx_len_ptr().* };
}

pub fn ra8_mipi_dsi_attach_handler(f: ?*const anyopaque, ctx: ?*anyopaque) u16 {
    ra8_mipi_dsi_event_fn_ptr().* = f;
    ra8_mipi_dsi_event_ctx_ptr().* = ctx;
    return 0;
}

pub fn ra8_mipi_dsi_dispatch_seq0() void {
    dp.seq0(dsi);
}

pub fn ra8_mipi_dsi_dispatch_seq1() void {
    dp.seq1(dsi);
}

pub fn ra8_mipi_dsi_dispatch_video() void {
    dp.video(dsi);
}

pub fn ra8_mipi_dsi_dispatch_receive() void {
    dp.receive(dsi, pending());
}

pub fn ra8_mipi_dsi_dispatch_fatal() void {
    dp.fatal(dsi);
}

pub fn ra8_mipi_dsi_dispatch_phy() void {
    dp.phy(dsi);
}

pub fn ra8_mipi_dsi_dispatch() void {
    dp.dispatch(dsi, pending());
}
