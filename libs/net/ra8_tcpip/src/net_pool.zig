//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap fixed-block packet pool over caller-supplied memory for `ra8_tcpip`.

const builtin = @import("builtin");
const std = @import("std");
pub const nt = @import("net_types.zig");

const pool_magic: u32 = 0x5041_434B;
const headroom: usize = 32;
const is_arm_freestanding = builtin.os.tag == .freestanding and
    (builtin.cpu.arch == .thumb or builtin.cpu.arch == .arm);

var s_host_pool_lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

/// Leaf critical section guarding packet-pool freelist and counters.
/// Masks interrupts via PRIMASK on Armv8-M freestanding to avoid priority-1
/// vs priority-4 spinlock deadlock; serializes host threads atomically.
const PoolGuard = struct {
    state: u32,
    fn enter() PoolGuard {
        if (comptime is_arm_freestanding) {
            const primask = asm volatile ("mrs %[ret], primask"
                : [ret] "=r" (-> u32),
            );
            asm volatile ("cpsid i" ::: .{ .memory = true });
            return .{ .state = primask };
        }
        if (comptime builtin.os.tag != .freestanding) {
            while (s_host_pool_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
                std.atomic.spinLoopHint();
            }
        }
        return .{ .state = 0 };
    }
    fn leave(self: PoolGuard) void {
        if (comptime is_arm_freestanding) {
            if ((self.state & 1) == 0) asm volatile ("cpsie i" ::: .{ .memory = true });
        } else if (comptime builtin.os.tag != .freestanding) {
            s_host_pool_lock.store(0, .release);
        }
    }
};

fn alignUpChecked(v: usize, align_bytes: usize) ?usize {
    const bumped = std.math.add(usize, v, align_bytes - 1) catch return null;
    return bumped & ~(align_bytes - 1);
}

pub fn init(pool: *nt.PacketPool, name: []const u8, payload_size: usize, memory: []u8) nt.NetError!void {
    if (payload_size == 0 or memory.len == 0) return error.InvalidSize;

    const base_addr = alignUpChecked(@intFromPtr(memory.ptr), @alignOf(nt.Packet)) orelse return error.InvalidSize;
    const end_addr = std.math.add(usize, @intFromPtr(memory.ptr), memory.len) catch return error.InvalidSize;
    if (base_addr >= end_addr) return error.InvalidSize;

    const pkt_hdr_sz = alignUpChecked(@sizeOf(nt.Packet), 8) orelse return error.InvalidSize;
    const payload_with_headroom = std.math.add(usize, payload_size, headroom) catch return error.InvalidSize;
    const data_stride = alignUpChecked(payload_with_headroom, 8) orelse return error.InvalidSize;
    const slot_stride = std.math.add(usize, pkt_hdr_sz, data_stride) catch return error.InvalidSize;
    if (slot_stride == 0 or end_addr - base_addr < slot_stride) return error.InvalidSize;

    const count: usize = (end_addr - base_addr) / slot_stride;
    pool.* = .{
        .magic = pool_magic,
        .name = name,
        .payload_size = payload_size,
        .start = @ptrFromInt(base_addr),
        .size = end_addr - base_addr,
        .total = count,
        .available = count,
        .available_list = null,
    };

    var head: ?*nt.Packet = null;
    var i: usize = count;
    while (i > 0) {
        i -= 1;
        const slot_addr = base_addr + i * slot_stride;
        const pkt: *nt.Packet = @ptrFromInt(slot_addr);
        const data_ptr: [*]u8 = @ptrFromInt(slot_addr + pkt_hdr_sz);
        pkt.* = .{
            .pool_owner = pool,
            .queue_next = head,
            .data_start = data_ptr,
            .data_end = data_ptr + data_stride,
            .prepend_ptr = data_ptr + headroom,
            .append_ptr = data_ptr + headroom,
        };
        head = pkt;
    }
    pool.available_list = head;
}

pub fn deinit(pool: *nt.PacketPool) nt.NetError!void {
    const guard = PoolGuard.enter();
    defer guard.leave();
    if (pool.magic != pool_magic) return error.InvalidArg;
    if (pool.available != pool.total) return error.NotEnabled;
    pool.* = .{};
}

pub fn allocate(pool: *nt.PacketPool) nt.NetError!*nt.Packet {
    const guard = PoolGuard.enter();
    if (pool.magic != pool_magic) {
        guard.leave();
        return error.InvalidArg;
    }
    if (pool.available == 0) {
        guard.leave();
        return error.NoPacket;
    }
    const pkt = pool.available_list orelse {
        guard.leave();
        return error.NoPacket;
    };
    pool.available_list = pkt.queue_next;
    pool.available -= 1;
    guard.leave();

    pkt.queue_next = null;
    pkt.next = null;
    pkt.last = null;
    if (pkt.data_start) |ds| {
        pkt.prepend_ptr = ds + headroom;
        pkt.append_ptr = ds + headroom;
    }
    pkt.length = 0;
    pkt.iface = null;
    return pkt;
}

pub fn release(pkt: *nt.Packet) nt.NetError!void {
    const guard = PoolGuard.enter();
    defer guard.leave();
    const pool = pkt.pool_owner orelse return error.InvalidArg;
    if (pool.magic != pool_magic) return error.InvalidArg;
    const start_addr = @intFromPtr(pool.start orelse return error.InvalidArg);
    const pkt_addr = @intFromPtr(pkt);
    if (pkt_addr < start_addr or pkt_addr - start_addr >= pool.size) return error.InvalidArg;
    if (pool.available >= pool.total) return error.InvalidArg;
    var cur = pool.available_list;
    while (cur) |node| : (cur = node.queue_next) {
        if (node == pkt) return error.InvalidArg;
    }
    pkt.next = null;
    pkt.last = null;
    pkt.length = 0;
    pkt.queue_next = pool.available_list;
    pool.available_list = pkt;
    pool.available += 1;
}

pub fn transmitRelease(pkt: *nt.Packet) nt.NetError!void {
    return release(pkt);
}

pub fn append(pkt: *nt.Packet, data: []const u8) nt.NetError!void {
    if (data.len == 0) return;
    const app = pkt.append_ptr orelse return error.InvalidArg;
    const end = pkt.data_end orelse return error.InvalidArg;
    if (@intFromPtr(app) > @intFromPtr(end) or data.len > @intFromPtr(end) - @intFromPtr(app)) {
        return error.InvalidSize;
    }
    const new_len = std.math.add(usize, pkt.length, data.len) catch return error.InvalidSize;
    @memcpy(app[0..data.len], data);
    pkt.append_ptr = app + data.len;
    pkt.length = new_len;
}

pub fn extractOffset(pkt: *const nt.Packet, offset: usize, dst: []u8) nt.NetError!usize {
    const prepend = pkt.prepend_ptr orelse return 0;
    const total = pkt.length;
    if (pkt.data_end) |end| {
        if (@intFromPtr(prepend) > @intFromPtr(end) or total > @intFromPtr(end) - @intFromPtr(prepend)) {
            return error.InvalidSize;
        }
    }
    if (offset >= total) return 0;
    const take: usize = @min(total - offset, dst.len);
    @memcpy(dst[0..take], prepend[offset .. offset + take]);
    return take;
}

pub fn retrieve(pkt: *const nt.Packet, dst: []u8) nt.NetError!usize {
    const limit = @min(dst.len, pkt.length);
    return extractOffset(pkt, 0, dst[0..limit]);
}

test "net_pool create, allocate, append, extract, release" {
    var mem: [8192]u8 align(8) = @splat(0);
    var pool: nt.PacketPool = .{};
    try pool.init("test", 1536, &mem);
    try std.testing.expect(pool.total >= 4);

    const pkt = try pool.allocate();
    const msg = "hello-tcpip";
    try pkt.append(msg);
    try std.testing.expectEqual(msg.len, pkt.len());

    var out: [16]u8 = @splat(0);
    const copied = try pkt.retrieve(&out);
    try std.testing.expectEqualSlices(u8, msg, out[0..copied]);

    var owned: ?*nt.Packet = pkt;
    nt.packetReleaseOwned(&owned);
    try std.testing.expect(owned == null);
    try pool.deinit();
}

test "net_pool concurrent allocate and release preserves freelist integrity" {
    if (comptime builtin.os.tag == .freestanding or builtin.single_threaded) return;
    const Ctx = struct {
        pool: *nt.PacketPool,
        failed: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
        ops: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        fn worker(self: *@This(), tid: u8) void {
            var i: usize = 0;
            while (i < 500) : (i += 1) {
                const pkt = self.pool.allocate() catch |err| {
                    if (err == error.NoPacket) {
                        std.atomic.spinLoopHint();
                        continue;
                    }
                    self.failed.store(true, .release);
                    return;
                };
                const stamp = [_]u8{ tid, @truncate(i) };
                pkt.append(&stamp) catch {
                    self.failed.store(true, .release);
                    pkt.release() catch {};
                    return;
                };
                var out: [4]u8 = @splat(0);
                const copied = pkt.retrieve(&out) catch {
                    self.failed.store(true, .release);
                    pkt.release() catch {};
                    return;
                };
                if (copied != stamp.len or out[0] != stamp[0] or out[1] != stamp[1]) {
                    self.failed.store(true, .release);
                    pkt.release() catch {};
                    return;
                }
                pkt.release() catch {
                    self.failed.store(true, .release);
                    return;
                };
                _ = self.ops.fetchAdd(1, .monotonic);
            }
        }
    };
    var mem: [64 * 256]u8 align(8) = @splat(0);
    var pool: nt.PacketPool = .{};
    try pool.init("mt", 128, &mem);
    const total = pool.total;
    var ctx = Ctx{ .pool = &pool };
    var threads: [4]std.Thread = undefined;
    for (&threads, 0..) |*t, idx| t.* = try std.Thread.spawn(.{}, Ctx.worker, .{ &ctx, @as(u8, @intCast(idx + 1)) });
    for (&threads) |*t| t.join();
    try std.testing.expect(!ctx.failed.load(.acquire));
    try std.testing.expect(ctx.ops.load(.monotonic) > 0);
    try std.testing.expectEqual(total, pool.available);
    try pool.deinit();
}

test "net_pool rejects alignUp overflow payload size and corrupted packet length" {
    var mem: [2048]u8 align(8) = @splat(0);
    var pool: nt.PacketPool = .{};
    try std.testing.expectError(
        error.InvalidSize,
        pool.init("overflow", std.math.maxInt(usize) - headroom, &mem),
    );
    try pool.init("small", 64, &mem);
    const pkt = try pool.allocate();
    pkt.length = 4096;
    var out: [16]u8 = @splat(0);
    try std.testing.expectError(error.InvalidSize, pkt.extractOffset(0, &out));
    try pkt.release();
    try pool.deinit();
}
