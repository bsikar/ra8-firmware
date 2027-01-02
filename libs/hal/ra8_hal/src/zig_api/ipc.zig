//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` dual-core IPC ABI.

const ipc_mod = @import("../internal/ipc.zig");

pub const Config = ipc_mod.Config;
pub const Attr = ipc_mod.Attr;

const ra8_ipc_init = @import("../direct/ipc.zig").ra8_ipc_init;
const ra8_ipc_deinit = @import("../direct/ipc.zig").ra8_ipc_deinit;
const ra8_ipc_reset_fifo = @import("../direct/ipc.zig").ra8_ipc_reset_fifo;
const ra8_ipc_set_event_mask = @import("../direct/ipc.zig").ra8_ipc_set_event_mask;
const ra8_ipc_channel_for_send = @import("../direct/ipc.zig").ra8_ipc_channel_for_send;
const ra8_ipc_channel_for_recv = @import("../direct/ipc.zig").ra8_ipc_channel_for_recv;
const ra8_ipc_send_event = @import("../direct/ipc.zig").ra8_ipc_send_event;
const ra8_ipc_clear_event = @import("../direct/ipc.zig").ra8_ipc_clear_event;
const ra8_ipc_send_message = @import("../direct/ipc.zig").ra8_ipc_send_message;
const ra8_ipc_send_message_retry = @import("../direct/ipc.zig").ra8_ipc_send_message_retry;
const ra8_ipc_send_burst = @import("../direct/ipc.zig").ra8_ipc_send_burst;
const ra8_ipc_recv_message = @import("../direct/ipc.zig").ra8_ipc_recv_message;
const ra8_ipc_recv_message_retry = @import("../direct/ipc.zig").ra8_ipc_recv_message_retry;
const ra8_ipc_recv_burst = @import("../direct/ipc.zig").ra8_ipc_recv_burst;
const ra8_ipc_get_status = @import("../direct/ipc.zig").ra8_ipc_get_status;
const ra8_ipc_clear_status = @import("../direct/ipc.zig").ra8_ipc_clear_status;
const ra8_ipc_clear_errors = @import("../direct/ipc.zig").ra8_ipc_clear_errors;
const ra8_ipc_can_send = @import("../direct/ipc.zig").ra8_ipc_can_send;
const ra8_ipc_has_data = @import("../direct/ipc.zig").ra8_ipc_has_data;
const ra8_ipc_get_attribution = @import("../direct/ipc.zig").ra8_ipc_get_attribution;
const ra8_ipc_install_isr = @import("../direct/ipc.zig").ra8_ipc_install_isr;
const ra8_ipc_uninstall_isr = @import("../direct/ipc.zig").ra8_ipc_uninstall_isr;
const ra8_ipc_sem_try_take = @import("../direct/ipc_sem_ring.zig").ra8_ipc_sem_try_take;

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

pub const attachEventHandler = @import("../direct/ipc.zig").ra8_ipc_attach_event_handler;
pub const attachHandler = @import("../direct/ipc.zig").ra8_ipc_attach_handler;
pub const canAccess = @import("../direct/ipc.zig").ra8_ipc_can_access;
pub const dispatch = @import("../direct/ipc.zig").ra8_ipc_dispatch;
pub const getNmiAttribution = @import("../direct/ipc.zig").ra8_ipc_get_nmi_attribution;
pub const getSemAttribution = @import("../direct/ipc.zig").ra8_ipc_get_sem_attribution;

pub const attachNmiHandler = @import("../direct/ipc_sem_ring.zig").ra8_ipc_attach_nmi_handler;
pub const dispatchNmi = @import("../direct/ipc_sem_ring.zig").ra8_ipc_dispatch_nmi;
pub const nmiClear = @import("../direct/ipc_sem_ring.zig").ra8_ipc_nmi_clear;
pub const nmiGetStatus = @import("../direct/ipc_sem_ring.zig").ra8_ipc_nmi_get_status;
pub const nmiSend = @import("../direct/ipc_sem_ring.zig").ra8_ipc_nmi_send;
pub const ringConsume = @import("../direct/ipc_sem_ring.zig").ra8_ipc_ring_consume;
pub const ringInit = @import("../direct/ipc_sem_ring.zig").ra8_ipc_ring_init;
pub const ringIsEmpty = @import("../direct/ipc_sem_ring.zig").ra8_ipc_ring_is_empty;
pub const ringIsFull = @import("../direct/ipc_sem_ring.zig").ra8_ipc_ring_is_full;
pub const ringProduce = @import("../direct/ipc_sem_ring.zig").ra8_ipc_ring_produce;
pub const semIsLocked = @import("../direct/ipc_sem_ring.zig").ra8_ipc_sem_is_locked;
pub const semRelease = @import("../direct/ipc_sem_ring.zig").ra8_ipc_sem_release;
pub const semTakeTimeout = @import("../direct/ipc_sem_ring.zig").ra8_ipc_sem_take_timeout;

pub const cpu1Halt = @import("../dual_core.zig").ra8_cpu1_halt;
pub const cpu1IsRunning = @import("../dual_core.zig").ra8_cpu1_is_running;
pub const cpu1Release = @import("../dual_core.zig").ra8_cpu1_release;
pub const dualCoreTestActcsrKey = @import("../dual_core.zig").actcsrTestKey;

pub const initRaw = @import("../direct/ipc.zig").ra8_ipc_init;
pub const channelForSendRaw = @import("../direct/ipc.zig").ra8_ipc_channel_for_send;
pub const channelForRecvRaw = @import("../direct/ipc.zig").ra8_ipc_channel_for_recv;
pub const sendBurstRaw = @import("../direct/ipc.zig").ra8_ipc_send_burst;
pub const recvMessageRaw = @import("../direct/ipc.zig").ra8_ipc_recv_message;
pub const recvMessageRetryRaw = @import("../direct/ipc.zig").ra8_ipc_recv_message_retry;
pub const recvBurstRaw = @import("../direct/ipc.zig").ra8_ipc_recv_burst;
pub const getStatusRaw = @import("../direct/ipc.zig").ra8_ipc_get_status;
pub const canSendRaw = @import("../direct/ipc.zig").ra8_ipc_can_send;
pub const hasDataRaw = @import("../direct/ipc.zig").ra8_ipc_has_data;
pub const getAttributionRaw = @import("../direct/ipc.zig").ra8_ipc_get_attribution;

pub const Ring = @import("../internal/ipc_sem_ring.zig").Ring;

test "ipc facade exposes channel and message wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "sendBurst"));
    try std.testing.expect(@hasDecl(@This(), "recvBurst"));
    try std.testing.expect(@hasDecl(@This(), "semTryTake"));
}
