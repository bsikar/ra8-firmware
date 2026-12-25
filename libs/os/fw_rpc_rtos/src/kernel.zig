//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Resident-image kernel queue binding for `fw_rpc_rtos` (`RA8FW-1621`),
//! forwarding to the first-party `fw_rtos` `IpcQueuePool` via `bind(...)`
//! rather than ThreadX `_txe_queue_*` symbols.

const tx = @import("api.zig");

pub const Vtable = struct {
    ctx: *anyopaque,
    send: *const fn (ctx: *anyopaque, qid: u32, src: [*]const u8, len: u32) i32,
    receive: *const fn (ctx: *anyopaque, qid: u32, dst: [*]u8, len: u32) i32,
    info_get: *const fn (ctx: *anyopaque, qid: u32, enqueued: *u32, available: *u32) i32,
};

pub var bound_vtable: ?Vtable = null;
pub var default_msg_bytes: u32 = tx.Message.max_bytes;

pub fn bind(vtable: Vtable, msg_bytes: u32) void {
    bound_vtable = vtable;
    default_msg_bytes = msg_bytes;
}

fn mapStatus(rc: i32) tx.Uint {
    if (rc == 0) return tx.Status.success;
    if (rc == @as(i32, @intCast(tx.Status.queue_empty))) return tx.Status.queue_empty;
    if (rc == @as(i32, @intCast(tx.Status.queue_full))) return tx.Status.queue_full;
    return 0xFF;
}

fn qidFrom(handle: tx.Handle) u32 {
    const raw = @intFromPtr(handle);
    if (raw == 0) return std.math.maxInt(u32);
    return std.math.cast(u32, raw - 1) orelse std.math.maxInt(u32);
}

const std = @import("std");

fn kernelSend(queue: tx.Handle, source: *anyopaque, wait: tx.Ulong) callconv(.c) tx.Uint {
    _ = wait;
    const vt = bound_vtable orelse return 0xFF;
    return mapStatus(vt.send(vt.ctx, qidFrom(queue), @ptrCast(source), default_msg_bytes));
}

fn kernelReceive(queue: tx.Handle, destination: *anyopaque, wait: tx.Ulong) callconv(.c) tx.Uint {
    _ = wait;
    const vt = bound_vtable orelse return 0xFF;
    return mapStatus(vt.receive(vt.ctx, qidFrom(queue), @ptrCast(destination), default_msg_bytes));
}

fn kernelInfoGet(
    queue: tx.Handle,
    name: ?*?[*:0]u8,
    enqueued: ?*tx.Ulong,
    available_storage: ?*tx.Ulong,
    first_suspended: ?*?*anyopaque,
    suspended_count: ?*tx.Ulong,
    next_queue: ?*?*anyopaque,
) callconv(.c) tx.Uint {
    _ = name;
    _ = first_suspended;
    _ = suspended_count;
    _ = next_queue;
    const vt = bound_vtable orelse return 0xFF;
    var enq: u32 = 0;
    var avail: u32 = 0;
    const rc = vt.info_get(vt.ctx, qidFrom(queue), &enq, &avail);
    if (rc != 0) return 0xFF;
    if (enqueued) |e| e.* = enq;
    if (available_storage) |a| a.* = avail;
    return tx.Status.success;
}

pub const api: tx.Api = .{
    .send = &kernelSend,
    .receive = &kernelReceive,
    .info_get = &kernelInfoGet,
};
