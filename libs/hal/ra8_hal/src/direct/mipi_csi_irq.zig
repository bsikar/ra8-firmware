//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the MIPI CSI ISR functions (RA8FW-627).

const common = @import("../hal_common.zig");
const irq = @import("../internal/mipi_csi_irq.zig");

const tag = "MIPI_CSI";
const base_addr: usize = 0x40347000;

const Csi = common.BaseOps(tag, base_addr);

pub const state_slot = common.SharedVar(irq.State, "__ra8_hal_direct_mipi_csi_irq_state", .{});

pub fn ra8_mipi_csi_attach_handler(f: irq.EventFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.rx = .{ .f = f, .ctx = ctx };
    return common.ok;
}

pub fn ra8_mipi_csi_attach_dl_handler(f: irq.LaneFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.dl = .{ .f = f, .ctx = ctx };
    return common.ok;
}

pub fn ra8_mipi_csi_attach_vc_handler(f: irq.VcFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.vc = .{ .f = f, .ctx = ctx };
    return common.ok;
}

pub fn ra8_mipi_csi_attach_pm_handler(f: irq.EventFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.pm = .{ .f = f, .ctx = ctx };
    return common.ok;
}

pub fn ra8_mipi_csi_attach_short_packet_handler(f: irq.EventFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.gst = .{ .f = f, .ctx = ctx };
    return common.ok;
}

pub fn ra8_mipi_csi_attach_error_handler(f: irq.ErrorFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.err = .{ .f = f, .ctx = ctx };
    return common.ok;
}

pub fn ra8_mipi_csi_dispatch() void {
    irq.dispatch(&state_slot.ptr().*, Csi{});
}

pub fn ra8_mipi_csi_dispatch_dl() void {
    irq.dispatchDl(&state_slot.ptr().*, Csi{});
}

pub fn ra8_mipi_csi_dispatch_vc() void {
    irq.dispatchVc(&state_slot.ptr().*, Csi{});
}

pub fn ra8_mipi_csi_dispatch_pm() void {
    irq.dispatchPm(&state_slot.ptr().*, Csi{});
}

pub fn ra8_mipi_csi_dispatch_short_packet() void {
    irq.dispatchShortPacket(&state_slot.ptr().*, Csi{});
}

/// RA8_PRIV: ra8_mipi_csi calls this from its deinit path.
pub fn ra8_mipi_csi_detach_all_handlers() void {
    state_slot.ptr().*.detachAll();
}

pub fn ra8_mipi_csi_set_virtual_channels(vc_mask: u16) u16 {
    return irq.setVirtualChannels(&state_slot.ptr().*, Csi{}, vc_mask);
}

pub fn ra8_mipi_csi_set_data_format(vc: u8, format: u8) u16 {
    return irq.setDataFormat(&state_slot.ptr().*, Csi{}, vc, format);
}
