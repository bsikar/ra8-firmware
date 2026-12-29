//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Resident-image kernel queue binding for `fw_rpc_rtos` (`RA8FW-1621`),
//! forwarding to the first-party `fw_rtos` `IpcQueuePool` via `bind(...)`
//! rather than ThreadX `_txe_queue_*` symbols.

const std = @import("std");
const tx = @import("api.zig");

const invalid_qid: u32 = std.math.maxInt(u32);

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

fn qidFrom(handle: tx.Handle) u32 {
    const raw = @intFromPtr(handle);
    if (raw == 0) return invalid_qid;
    return std.math.cast(u32, raw - 1) orelse invalid_qid;
}

fn kernelSend(queue: tx.Handle, source: *anyopaque, wait: tx.Ulong) tx.Uint {
    _ = wait;
    const vt = bound_vtable orelse return tx.Status.failure;
    const src: [*]const u8 = @ptrCast(source);
    return tx.statusFromReturnCode(vt.send(vt.ctx, qidFrom(queue), src, default_msg_bytes));
}

fn kernelReceive(queue: tx.Handle, destination: *anyopaque, wait: tx.Ulong) tx.Uint {
    _ = wait;
    const vt = bound_vtable orelse return tx.Status.failure;
    const dst: [*]u8 = @ptrCast(destination);
    return tx.statusFromReturnCode(vt.receive(vt.ctx, qidFrom(queue), dst, default_msg_bytes));
}

fn kernelInfoGet(
    queue: tx.Handle,
    name: ?*?[*:0]u8,
    enqueued: ?*tx.Ulong,
    available_storage: ?*tx.Ulong,
    first_suspended: ?*?*anyopaque,
    suspended_count: ?*tx.Ulong,
    next_queue: ?*?*anyopaque,
) tx.Uint {
    _ = name;
    _ = first_suspended;
    _ = suspended_count;
    _ = next_queue;
    const vt = bound_vtable orelse return tx.Status.failure;
    var enq: u32 = 0;
    var avail: u32 = 0;
    tx.decodeReturnCode(vt.info_get(vt.ctx, qidFrom(queue), &enq, &avail)) catch
        return tx.Status.failure;
    if (enqueued) |e| e.* = enq;
    if (available_storage) |a| a.* = avail;
    return tx.Status.success;
}

pub const api: tx.Api = .{
    .send = &kernelSend,
    .receive = &kernelReceive,
    .info_get = &kernelInfoGet,
};
