//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The RTOS queue services as code inside a module reaches them: through a
//! caller-supplied `Dispatcher` (for host unit tests) or via `moduleDispatcher`
//! forwarding over `fw_rtos` `SVC #2` (`queue_create`, `queue_send`,
//! `queue_recv`, `queue_info`).

const std = @import("std");
const builtin = @import("builtin");
const tx = @import("api.zig");

const is_armv8m_target = builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

pub const Dispatcher = *const fn (
    request: tx.Ulong,
    param_1: tx.Ulong,
    param_2: tx.Ulong,
    param_3: tx.Ulong,
) callconv(.c) tx.Ulong;

pub const Request = struct {
    pub const queue_info_get: tx.Ulong = 38;
    pub const queue_receive: tx.Ulong = 42;
    pub const queue_send: tx.Ulong = 43;
};

pub const Extra = struct {
    pub const enqueued = 0;
    pub const available_storage = 1;
    pub const first_suspended = 2;
    pub const suspended_count = 3;
    pub const next_queue = 4;
    pub const words = 5;
};

pub const QueueRef = struct {
    dispatcher: Dispatcher,
    queue: *anyopaque,

    pub fn handle(self: *QueueRef) tx.Handle {
        return self;
    }
};

pub const api: tx.Api = .{ .send = send, .receive = receive, .info_get = infoGet };

fn moduleSvc(kind: u32, arg0: u32, arg1: u32, arg2: u32) i32 {
    if (comptime is_armv8m_target) {
        return asm volatile ("svc #2"
            : [ret] "={r0}" (-> i32),
            : [k] "{r0}" (kind),
              [a0] "{r1}" (arg0),
              [a1] "{r2}" (arg1),
              [a2] "{r3}" (arg2),
            : .{ .memory = true, .r12 = true, .lr = true });
    }
    return -1;
}

/// Allocate a kernel-managed RMOD IPC queue via `SVC #2` (`SyscallKind.queue_create = 14`),
/// returning a non-null `Handle` (`qid + 1`) or `null` on failure.
pub fn moduleCreateQueue(msg_bytes: u32) ?*anyopaque {
    const qid = moduleSvc(14, msg_bytes, 0, 0);
    if (qid < 0) return null;
    return @ptrFromInt(@as(usize, @intCast(qid)) + 1);
}

const ModuleQueueInfo = extern struct {
    enqueued: u32 = 0,
    available: u32 = 0,
};

fn mapSvcStatus(rc: i32) tx.Ulong {
    if (rc == 0) return tx.Status.success;
    if (rc == @as(i32, @intCast(tx.Status.queue_empty))) return tx.Status.queue_empty;
    if (rc == @as(i32, @intCast(tx.Status.queue_full))) return tx.Status.queue_full;
    return 0xFF;
}

/// Returns a `Dispatcher` backed by `fw_rtos` `SVC #2` syscalls for
/// queues with fixed `msg_bytes` messages.
pub fn moduleDispatcher(comptime msg_bytes: u32) Dispatcher {
    const S = struct {
        fn dispatch(request: tx.Ulong, p1: tx.Ulong, p2: tx.Ulong, p3: tx.Ulong) callconv(.c) tx.Ulong {
            const qid: u32 = if (p1 > 0) std.math.cast(u32, p1 - 1) orelse return 0xFF else return 0xFF;
            switch (request) {
                Request.queue_send => {
                    if (p2 == 0) return 0xFF;
                    const p2_u32 = std.math.cast(u32, p2) orelse return 0xFF;
                    return mapSvcStatus(moduleSvc(6, qid, p2_u32, msg_bytes));
                },
                Request.queue_receive => {
                    if (p2 == 0) return 0xFF;
                    const p2_u32 = std.math.cast(u32, p2) orelse return 0xFF;
                    return mapSvcStatus(moduleSvc(7, qid, p2_u32, msg_bytes));
                },
                Request.queue_info_get => {
                    const p3_addr = std.math.cast(usize, p3) orelse return 0xFF;
                    if (p3_addr == 0 or (p3_addr % @alignOf(tx.Ulong)) != 0) return 0xFF;
                    const extra: *[Extra.words]tx.Ulong = @ptrFromInt(p3_addr);
                    var info = ModuleQueueInfo{};
                    const rc = moduleSvc(13, qid, @intFromPtr(&info), 0);
                    if (rc != 0) return 0xFF;
                    if (extra[Extra.enqueued] != 0) {
                        const ea = std.math.cast(usize, extra[Extra.enqueued]) orelse return 0xFF;
                        if ((ea % @alignOf(tx.Ulong)) != 0) return 0xFF;
                        const out: *tx.Ulong = @ptrFromInt(ea);
                        out.* = info.enqueued;
                    }
                    if (extra[Extra.available_storage] != 0) {
                        const aa = std.math.cast(usize, extra[Extra.available_storage]) orelse return 0xFF;
                        if ((aa % @alignOf(tx.Ulong)) != 0) return 0xFF;
                        const out: *tx.Ulong = @ptrFromInt(aa);
                        out.* = info.available;
                    }
                    return tx.Status.success;
                },
                else => return 0xFF,
            }
        }
    };
    return &S.dispatch;
}

fn from(handle: tx.Handle) *const QueueRef {
    return @ptrCast(@alignCast(handle));
}

fn word(pointer: anytype) tx.Ulong {
    return @intCast(@intFromPtr(pointer));
}

fn send(handle: tx.Handle, source: *anyopaque, wait: tx.Ulong) callconv(.c) tx.Uint {
    const ref = from(handle);
    return @truncate(ref.dispatcher(Request.queue_send, word(ref.queue), word(source), wait));
}

fn receive(handle: tx.Handle, destination: *anyopaque, wait: tx.Ulong) callconv(.c) tx.Uint {
    const ref = from(handle);
    return @truncate(ref.dispatcher(Request.queue_receive, word(ref.queue), word(destination), wait));
}

fn infoGet(
    handle: tx.Handle,
    name: ?*?[*:0]u8,
    enqueued: ?*tx.Ulong,
    available_storage: ?*tx.Ulong,
    first_suspended: ?*?*anyopaque,
    suspended_count: ?*tx.Ulong,
    next_queue: ?*?*anyopaque,
) callconv(.c) tx.Uint {
    const ref = from(handle);
    var extra: [Extra.words]tx.Ulong = undefined;
    extra[Extra.enqueued] = word(enqueued);
    extra[Extra.available_storage] = word(available_storage);
    extra[Extra.first_suspended] = word(first_suspended);
    extra[Extra.suspended_count] = word(suspended_count);
    extra[Extra.next_queue] = word(next_queue);
    return @truncate(ref.dispatcher(Request.queue_info_get, word(ref.queue), word(name), word(&extra)));
}
