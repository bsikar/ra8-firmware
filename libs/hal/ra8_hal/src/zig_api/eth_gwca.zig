//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Ethernet GWCA controller & descriptors.

const hal_common = @import("../hal_common.zig");
const q = @import("../internal/eth_gwca_queue.zig");
const r = @import("../internal/eth_gwca_recv.zig");

pub const Desc = q.Desc;
pub const ExtDesc = q.ExtDesc;
pub const QueueCfg = q.QueueCfg;
pub const DefaultState = r.DefaultState;
pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

pub const step_ok_1: u32 = 1;
pub const step_ok_2: u32 = 2;
pub const step_ok_3: u32 = 3;
pub const step_ok_4: u32 = 4;
pub const step_ok_5: u32 = 5;
pub const step_ok_6: u32 = 6;
pub const step_fail_1: u32 = 0x11;
pub const step_fail_2: u32 = 0x12;
pub const step_fail_3: u32 = 0x13;
pub const step_fail_4: u32 = 0x14;
pub const step_fail_5: u32 = 0x15;
pub const step_fail_6: u32 = 0x16;

pub fn openStep() u32 {
    return @import("../eth_gwca_bringup.zig").g_ra8_eth_gwca_open_step_slot.ptr().*;
}
pub fn preStep() u32 {
    return @import("../eth_gwca_bringup.zig").g_ra8_eth_gwca_pre_step_slot.ptr().*;
}
pub fn bringUpStep() u32 {
    return @import("../eth_gwca_bringup.zig").g_ra8_eth_gwca_bring_up_step_slot.ptr().*;
}

const gwca_q_unit = @import("../eth_gwca_queue.zig");
pub fn setLinkfixEntry(entry: ?*volatile anyopaque, chain_head: ?*const anyopaque) void {
    const e = entry orelse return;
    gwca_q_unit.setLinkfixEntry(@ptrCast(@alignCast(e)), chain_head);
}
pub fn decodePtr(desc: ?*const volatile anyopaque) ?[*]u8 {
    const d: ?*const volatile Desc = if (desc) |p| @ptrCast(@alignCast(p)) else null;
    return gwca_q_unit.decodePtr(d);
}

pub inline fn ra8_eth_gwca_init() u16 {
    const target = @import("../eth_gwca_life.zig").ra8_eth_gwca_init;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_eth_gwca_deinit() u16 {
    const target = @import("../eth_gwca_life.zig").ra8_eth_gwca_deinit;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_eth_gwca_get_status(_p0: ?*u32) u16 {
    const target = @import("../eth_gwca_events.zig").ra8_eth_gwca_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_eth_gwca_clear_status(_p0: u32) u16 {
    const target = @import("../eth_gwca_events.zig").ra8_eth_gwca_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_eth_gwca_attach_handler(_p0: ?EventFn, _p1: ?*anyopaque) u16 {
    const target = @import("../eth_gwca_events.zig").ra8_eth_gwca_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_eth_gwca_dispatch() void {
    const target = @import("../eth_gwca_events.zig").ra8_eth_gwca_dispatch;
    target();
}
pub inline fn ra8_eth_gwca_enter_stop() u16 {
    const target = @import("../eth_gwca_life.zig").ra8_eth_gwca_enter_stop;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_eth_gwca_exit_stop() u16 {
    return @import("../direct.zig").ra8_eth_gwca_exit_stop();
}
pub inline fn ra8_eth_gwca_set_operation_mode(mode: u32) u16 {
    return @import("../direct.zig").ra8_eth_gwca_set_operation_mode(mode);
}
pub inline fn ra8_eth_gwca_axi_init() u16 {
    return @import("../direct.zig").ra8_eth_gwca_axi_init();
}
pub inline fn ra8_eth_gwca_install_linkfix(_p0: ?*volatile anyopaque, _p1: u32) u16 {
    const target = @import("../eth_gwca_bringup.zig").ra8_eth_gwca_install_linkfix;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_eth_gwca_bring_up(_p0: ?*volatile anyopaque, _p1: u32) u16 {
    const target = @import("../eth_gwca_bringup.zig").ra8_eth_gwca_bring_up;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub fn ra8_eth_gwca_configure_queue(table: ?*volatile anyopaque, queue: u32, cfg: ?*const QueueCfg) u16 {
    const t: ?[*]volatile Desc = if (table) |p| @ptrCast(@alignCast(p)) else null;
    return gwca_q_unit.ra8_eth_gwca_configure_queue(t, queue, cfg);
}
pub const ra8_eth_gwca_reload_queue = gwca_q_unit.ra8_eth_gwca_reload_queue;
pub fn ra8_eth_gwca_init_ring(chain: ?*volatile anyopaque, ring_depth: u32, slot_bytes: u32) u16 {
    const c: ?[*]volatile Desc = if (chain) |p| @ptrCast(@alignCast(p)) else null;
    return gwca_q_unit.ra8_eth_gwca_init_ring(c, ring_depth, slot_bytes);
}
pub fn ra8_eth_gwca_set_descriptor_buffer(desc: ?*volatile anyopaque, buffer: ?*anyopaque) u16 {
    const d: ?*volatile Desc = if (desc) |p| @ptrCast(@alignCast(p)) else null;
    return gwca_q_unit.ra8_eth_gwca_set_descriptor_buffer(d, buffer);
}
pub fn ra8_eth_gwca_attach_buffers(chain: ?*volatile anyopaque, ring_depth: u32, slot_bytes: u32, pool: ?[*]u8) u16 {
    const c: ?[*]volatile Desc = if (chain) |p| @ptrCast(@alignCast(p)) else null;
    return gwca_q_unit.ra8_eth_gwca_attach_buffers(c, ring_depth, slot_bytes, pool);
}
pub const ra8_eth_gwca_kick_tx = gwca_q_unit.ra8_eth_gwca_kick_tx;
pub fn ra8_eth_gwca_find_slot(chain: ?*const volatile anyopaque, ring_depth: u32, match_dt: u8, start_idx: u32, out_index: ?*u32) u16 {
    const c: ?[*]const volatile Desc = if (chain) |p| @ptrCast(@alignCast(p)) else null;
    return gwca_q_unit.ra8_eth_gwca_find_slot(c, ring_depth, match_dt, start_idx, out_index);
}
pub fn ra8_eth_gwca_tx_frame(chain: ?*volatile anyopaque, ring_depth: u32, tail_idx: ?*u32, frame: ?[*]const u8, frame_len: u32, slot_bytes: u32) u16 {
    const c: ?[*]volatile Desc = if (chain) |p| @ptrCast(@alignCast(p)) else null;
    return gwca_q_unit.ra8_eth_gwca_tx_frame(c, ring_depth, tail_idx, frame, frame_len, slot_bytes);
}
pub inline fn ra8_eth_gwca_rx_frame(chain: ?*volatile anyopaque, ring_depth: u32, head_idx: ?*u32, out_frame: ?[*]u8, out_capacity: u32, slot_bytes: u32, out_len: ?*u32) u16 {
    return @import("../direct.zig").ra8_eth_gwca_rx_frame(chain, ring_depth, head_idx, out_frame, out_capacity, slot_bytes, out_len);
}
pub inline fn ra8_eth_gwca_default_open(_p0: ?*DefaultState) u16 {
    const target = @import("../eth_gwca_open.zig").ra8_eth_gwca_default_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_eth_gwca_default_send(state: ?*DefaultState, frame: ?[*]const u8, len: u32) u16 {
    return @import("../direct.zig").ra8_eth_gwca_default_send(state, frame, len);
}
pub inline fn ra8_eth_gwca_default_recv(state: ?*DefaultState, out_frame: ?[*]u8, out_capacity: u32, out_len: ?*u32) u16 {
    return @import("../direct.zig").ra8_eth_gwca_default_recv(state, out_frame, out_capacity, out_len);
}
