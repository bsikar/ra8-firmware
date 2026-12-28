//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` dual-core IPC ABI.

const hal_abi = @import("../ra8_hal.zig").abi;
const ipc_mod = @import("../internal/ipc.zig");

pub const Config = ipc_mod.Config;
pub const Attr = ipc_mod.Attr;

const ra8_ipc_init = hal_abi.ra8_ipc_init;
extern fn ra8_ipc_deinit(channel: u8) callconv(.c) u16;
extern fn ra8_ipc_reset_fifo(channel: u8) callconv(.c) u16;
extern fn ra8_ipc_set_event_mask(channel: u8, mask: u32) callconv(.c) u16;
extern fn ra8_ipc_channel_for_send(core: u8, pair: u8, out_channel: ?*u8) callconv(.c) u16;
extern fn ra8_ipc_channel_for_recv(core: u8, pair: u8, out_channel: ?*u8) callconv(.c) u16;
const ra8_ipc_send_event = hal_abi.ra8_ipc_send_event;
extern fn ra8_ipc_clear_event(channel: u8, event_id: u8) callconv(.c) u16;
extern fn ra8_ipc_send_message(channel: u8, message: u32) callconv(.c) u16;
extern fn ra8_ipc_send_message_retry(channel: u8, message: u32, max_retries: u16) callconv(.c) u16;
extern fn ra8_ipc_send_burst(channel: u8, data: ?[*]const u32, count: u32, out_written: ?*u32) callconv(.c) u16;
extern fn ra8_ipc_recv_message(channel: u8, out_msg: ?*u32) callconv(.c) u16;
extern fn ra8_ipc_recv_message_retry(channel: u8, out_msg: ?*u32, max_retries: u16) callconv(.c) u16;
extern fn ra8_ipc_recv_burst(channel: u8, out_data: ?[*]u32, capacity: u32, out_read: ?*u32) callconv(.c) u16;
extern fn ra8_ipc_get_status(channel: u8, out_sta: ?*u32) callconv(.c) u16;
extern fn ra8_ipc_clear_status(channel: u8, mask: u32) callconv(.c) u16;
extern fn ra8_ipc_clear_errors(channel: u8) callconv(.c) u16;
extern fn ra8_ipc_can_send(channel: u8, out_can_send: ?*bool) callconv(.c) u16;
extern fn ra8_ipc_has_data(channel: u8, out_has_data: ?*bool) callconv(.c) u16;
extern fn ra8_ipc_get_attribution(channel: u8, out_attr: ?*Attr) callconv(.c) u16;
const ra8_ipc_install_isr = hal_abi.ra8_ipc_install_isr;
extern fn ra8_ipc_uninstall_isr(unit: u8) callconv(.c) u16;
inline fn ra8_ipc_sem_try_take(sem_id: u8) u16 {
    return @import("../direct.zig").ra8_ipc_sem_try_take(sem_id);
}

pub fn init(cfg: *const Config) u16 {
    return ra8_ipc_init(cfg);
}

pub const deinit = ra8_ipc_deinit;

pub const resetFifo = ra8_ipc_reset_fifo;

pub const setEventMask = ra8_ipc_set_event_mask;

pub fn channelForSend(core: u8, pair: u8, out_channel: *u8) u16 {
    return ra8_ipc_channel_for_send(core, pair, out_channel);
}

pub fn channelForRecv(core: u8, pair: u8, out_channel: *u8) u16 {
    return ra8_ipc_channel_for_recv(core, pair, out_channel);
}

pub const sendEvent = ra8_ipc_send_event;

pub const clearEvent = ra8_ipc_clear_event;

pub const sendMessage = ra8_ipc_send_message;

pub const sendMessageRetry = ra8_ipc_send_message_retry;

pub fn sendBurst(channel: u8, data: []const u32, out_written: *u32) u16 {
    return ra8_ipc_send_burst(channel, data.ptr, @intCast(data.len), out_written);
}

pub fn recvMessage(channel: u8, out_msg: *u32) u16 {
    return ra8_ipc_recv_message(channel, out_msg);
}

pub fn recvMessageRetry(channel: u8, out_msg: *u32, max_retries: u16) u16 {
    return ra8_ipc_recv_message_retry(channel, out_msg, max_retries);
}

pub fn recvBurst(channel: u8, out_data: []u32, out_read: *u32) u16 {
    return ra8_ipc_recv_burst(channel, out_data.ptr, @intCast(out_data.len), out_read);
}

pub fn getStatus(channel: u8, out_sta: *u32) u16 {
    return ra8_ipc_get_status(channel, out_sta);
}

pub const clearStatus = ra8_ipc_clear_status;

pub const clearErrors = ra8_ipc_clear_errors;

pub fn canSend(channel: u8, out_can_send: *bool) u16 {
    return ra8_ipc_can_send(channel, out_can_send);
}

pub fn hasData(channel: u8, out_has_data: *bool) u16 {
    return ra8_ipc_has_data(channel, out_has_data);
}

pub fn getAttribution(channel: u8, out_attr: *Attr) u16 {
    return ra8_ipc_get_attribution(channel, out_attr);
}

pub const installIsr = ra8_ipc_install_isr;

pub const uninstallIsr = ra8_ipc_uninstall_isr;

pub const semTryTake = ra8_ipc_sem_try_take;

test "ipc facade exposes channel and message wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "sendBurst"));
    try std.testing.expect(@hasDecl(@This(), "recvBurst"));
    try std.testing.expect(@hasDecl(@This(), "semTryTake"));
}
