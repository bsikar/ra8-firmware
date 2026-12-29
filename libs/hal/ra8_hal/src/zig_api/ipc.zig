//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` dual-core IPC ABI.

const hal_common = @import("../hal_common.zig");
const hal_abi = @import("../ra8_hal.zig").abi;
const ipc_mod = @import("../internal/ipc.zig");

pub const Config = ipc_mod.Config;
pub const Attr = ipc_mod.Attr;

const ra8_ipc_init = hal_abi.ra8_ipc_init;
inline fn ra8_ipc_deinit(_p0: u8) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_ipc_reset_fifo(_p0: u8) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_reset_fifo;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_ipc_set_event_mask(_p0: u8, _p1: u32) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_set_event_mask;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ipc_channel_for_send(_p0: u8, _p1: u8, _p2: ?*u8) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_channel_for_send;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
inline fn ra8_ipc_channel_for_recv(_p0: u8, _p1: u8, _p2: ?*u8) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_channel_for_recv;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
const ra8_ipc_send_event = hal_abi.ra8_ipc_send_event;
inline fn ra8_ipc_clear_event(_p0: u8, _p1: u8) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_clear_event;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ipc_send_message(_p0: u8, _p1: u32) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_send_message;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ipc_send_message_retry(_p0: u8, _p1: u32, _p2: u16) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_send_message_retry;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
inline fn ra8_ipc_send_burst(_p0: u8, _p1: ?[*]const u32, _p2: u32, _p3: ?*u32) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_send_burst;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_ipc_recv_message(_p0: u8, _p1: ?*u32) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_recv_message;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ipc_recv_message_retry(_p0: u8, _p1: ?*u32, _p2: u16) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_recv_message_retry;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
inline fn ra8_ipc_recv_burst(_p0: u8, _p1: ?[*]u32, _p2: u32, _p3: ?*u32) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_recv_burst;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_ipc_get_status(_p0: u8, _p1: ?*u32) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ipc_clear_status(_p0: u8, _p1: u32) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ipc_clear_errors(_p0: u8) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_clear_errors;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_ipc_can_send(_p0: u8, _p1: ?*bool) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_can_send;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ipc_has_data(_p0: u8, _p1: ?*bool) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_has_data;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ipc_get_attribution(_p0: u8, _p1: ?*Attr) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_get_attribution;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
const ra8_ipc_install_isr = hal_abi.ra8_ipc_install_isr;
inline fn ra8_ipc_uninstall_isr(_p0: u8) u16 {
    const target = @import("../direct/ipc.zig").ra8_ipc_uninstall_isr;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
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
