//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo C-ABI packet pool compatibility layer over caller-supplied memory.

const builtin = @import("builtin");
const std = @import("std");
pub const nt = @import("net_types");

const k_headroom: usize = 32;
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

pub export fn _nx_packet_pool_create(
    pool_opt: ?*nt.NxPacketPool,
    name_opt: ?[*:0]u8,
    payload_size: usize,
    pool_start_opt: ?*anyopaque,
    pool_size: usize,
) callconv(.c) u32 {
    const pool = pool_opt orelse return nt.NX_PTR_ERROR;
    const raw_mem = pool_start_opt orelse return nt.NX_PTR_ERROR;
    if (payload_size == 0 or pool_size == 0) return nt.NX_SIZE_ERROR;

    const base_addr = alignUpChecked(@intFromPtr(raw_mem), @alignOf(nt.NxPacket)) orelse return nt.NX_SIZE_ERROR;
    const end_addr = std.math.add(usize, @intFromPtr(raw_mem), pool_size) catch return nt.NX_SIZE_ERROR;
    if (base_addr >= end_addr) return nt.NX_SIZE_ERROR;

    const pkt_hdr_sz = alignUpChecked(@sizeOf(nt.NxPacket), 8) orelse return nt.NX_SIZE_ERROR;
    const payload_with_headroom = std.math.add(usize, payload_size, k_headroom) catch return nt.NX_SIZE_ERROR;
    const data_stride = alignUpChecked(payload_with_headroom, 8) orelse return nt.NX_SIZE_ERROR;
    const slot_stride = std.math.add(usize, pkt_hdr_sz, data_stride) catch return nt.NX_SIZE_ERROR;
    if (slot_stride == 0 or end_addr - base_addr < slot_stride) return nt.NX_SIZE_ERROR;

    const count: usize = (end_addr - base_addr) / slot_stride;
    const count_typed = std.math.cast(@TypeOf(pool.nx_packet_pool_total), count) orelse return nt.NX_SIZE_ERROR;
    pool.* = .{};
    pool.nx_packet_pool_id = nt.NX_POOL_ID;
    pool.nx_packet_pool_name = name_opt;
    pool.nx_packet_pool_payload_size = payload_size;
    pool.nx_packet_pool_start = @ptrFromInt(base_addr);
    pool.nx_packet_pool_size = end_addr - base_addr;
    pool.nx_packet_pool_total = count_typed;
    pool.nx_packet_pool_available = count_typed;

    var head: ?*nt.NxPacket = null;
    var i: usize = count;
    while (i > 0) {
        i -= 1;
        const slot_addr = base_addr + i * slot_stride;
        const pkt: *nt.NxPacket = @ptrFromInt(slot_addr);
        const data_ptr: [*]u8 = @ptrFromInt(slot_addr + pkt_hdr_sz);
        pkt.* = .{
            .nx_packet_pool_owner = pool,
            .nx_packet_queue_next = head,
            .nx_packet_data_start = data_ptr,
            .nx_packet_data_end = data_ptr + data_stride,
            .nx_packet_prepend_ptr = data_ptr + k_headroom,
            .nx_packet_append_ptr = data_ptr + k_headroom,
        };
        head = pkt;
    }
    pool.nx_packet_pool_available_list = head;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_pool_create(
    pool_opt: ?*nt.NxPacketPool,
    name_opt: ?[*:0]u8,
    payload_size: usize,
    pool_start_opt: ?*anyopaque,
    pool_size: usize,
    cb_size: u32,
) callconv(.c) u32 {
    if (cb_size != @sizeOf(nt.NxPacketPool)) return nt.NX_PTR_ERROR;
    return _nx_packet_pool_create(pool_opt, name_opt, payload_size, pool_start_opt, pool_size);
}

pub export fn nx_packet_pool_delete(pool_opt: ?*nt.NxPacketPool) callconv(.c) u32 {
    const pool = pool_opt orelse return nt.NX_PTR_ERROR;
    const guard = PoolGuard.enter();
    defer guard.leave();
    if (pool.nx_packet_pool_id != nt.NX_POOL_ID) return nt.NX_PTR_ERROR;
    if (pool.nx_packet_pool_available != pool.nx_packet_pool_total) return nt.NX_NOT_ENABLED;
    pool.* = .{};
    return nt.NX_SUCCESS;
}

pub fn _nxe_packet_pool_delete(pool_opt: ?*nt.NxPacketPool) callconv(.c) u32 {
    return nx_packet_pool_delete(pool_opt);
}

pub export fn nx_packet_allocate(
    pool_opt: ?*nt.NxPacketPool,
    packet_ptr_opt: ?*?*nt.NxPacket,
    _: u32,
    _: usize,
) callconv(.c) u32 {
    const pool = pool_opt orelse return nt.NX_PTR_ERROR;
    const out = packet_ptr_opt orelse return nt.NX_PTR_ERROR;
    const guard = PoolGuard.enter();
    if (pool.nx_packet_pool_id != nt.NX_POOL_ID) {
        guard.leave();
        return nt.NX_PTR_ERROR;
    }
    if (pool.nx_packet_pool_available == 0) {
        guard.leave();
        out.* = null;
        return nt.NX_NO_PACKET;
    }
    const pkt = pool.nx_packet_pool_available_list orelse {
        guard.leave();
        out.* = null;
        return nt.NX_NO_PACKET;
    };
    pool.nx_packet_pool_available_list = pkt.nx_packet_queue_next;
    pool.nx_packet_pool_available -= 1;
    guard.leave();
    pkt.nx_packet_queue_next = null;
    pkt.nx_packet_next = null;
    pkt.nx_packet_last = null;
    if (pkt.nx_packet_data_start) |ds| {
        pkt.nx_packet_prepend_ptr = ds + k_headroom;
        pkt.nx_packet_append_ptr = ds + k_headroom;
    }
    pkt.nx_packet_length = 0;
    pkt.nx_packet_address.nx_packet_interface_ptr = null;
    out.* = pkt;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_allocate(
    pool_opt: ?*nt.NxPacketPool,
    packet_ptr_opt: ?*?*nt.NxPacket,
    packet_type: u32,
    wait_option: usize,
) callconv(.c) u32 {
    return nx_packet_allocate(pool_opt, packet_ptr_opt, packet_type, wait_option);
}

pub export fn nx_packet_release(pkt_opt: ?*nt.NxPacket) callconv(.c) u32 {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    const guard = PoolGuard.enter();
    defer guard.leave();
    const pool = pkt.nx_packet_pool_owner orelse return nt.NX_PTR_ERROR;
    if (pool.nx_packet_pool_id != nt.NX_POOL_ID) return nt.NX_PTR_ERROR;
    const start_addr = @intFromPtr(pool.nx_packet_pool_start orelse return nt.NX_PTR_ERROR);
    const pkt_addr = @intFromPtr(pkt);
    if (pkt_addr < start_addr or pkt_addr - start_addr >= pool.nx_packet_pool_size) return nt.NX_PTR_ERROR;
    if (pool.nx_packet_pool_available >= pool.nx_packet_pool_total) return nt.NX_PTR_ERROR;
    var cur = pool.nx_packet_pool_available_list;
    while (cur) |node| : (cur = node.nx_packet_queue_next) {
        if (node == pkt) return nt.NX_PTR_ERROR;
    }
    pkt.nx_packet_next = null;
    pkt.nx_packet_last = null;
    pkt.nx_packet_length = 0;
    pkt.nx_packet_queue_next = pool.nx_packet_pool_available_list;
    pool.nx_packet_pool_available_list = pkt;
    pool.nx_packet_pool_available += 1;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_release(pkt_ptr_opt: ?*?*nt.NxPacket) callconv(.c) u32 {
    const ptr = pkt_ptr_opt orelse return nt.NX_PTR_ERROR;
    const pkt = ptr.* orelse return nt.NX_PTR_ERROR;
    ptr.* = null;
    return nx_packet_release(pkt);
}

pub export fn nx_packet_transmit_release(pkt_opt: ?*nt.NxPacket) callconv(.c) u32 {
    return nx_packet_release(pkt_opt);
}

pub fn _nxe_packet_transmit_release(pkt_ptr_opt: ?*?*nt.NxPacket) callconv(.c) u32 {
    return _nxe_packet_release(pkt_ptr_opt);
}

pub export fn nx_packet_data_append(
    pkt_opt: ?*nt.NxPacket,
    data_opt: ?*const anyopaque,
    data_size: usize,
    _: ?*nt.NxPacketPool,
    _: usize,
) callconv(.c) u32 {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    if (data_size == 0) return nt.NX_SUCCESS;
    const src: [*]const u8 = @ptrCast(data_opt orelse return nt.NX_PTR_ERROR);
    const app = pkt.nx_packet_append_ptr orelse return nt.NX_PTR_ERROR;
    const end = pkt.nx_packet_data_end orelse return nt.NX_PTR_ERROR;
    const sz: usize = @intCast(data_size);
    if (@intFromPtr(app) > @intFromPtr(end) or sz > @intFromPtr(end) - @intFromPtr(app)) return nt.NX_SIZE_ERROR;
    const new_len = std.math.add(usize, pkt.nx_packet_length, data_size) catch return nt.NX_SIZE_ERROR;
    @memcpy(app[0..sz], src[0..sz]);
    pkt.nx_packet_append_ptr = app + sz;
    pkt.nx_packet_length = new_len;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_data_append(
    pkt_opt: ?*nt.NxPacket,
    data_opt: ?*const anyopaque,
    data_size: usize,
    pool_opt: ?*nt.NxPacketPool,
    wait_option: usize,
) callconv(.c) u32 {
    return nx_packet_data_append(pkt_opt, data_opt, data_size, pool_opt, wait_option);
}

pub export fn nx_packet_data_extract_offset(
    pkt_opt: ?*const nt.NxPacket,
    offset: usize,
    buf_opt: ?*anyopaque,
    buf_len: usize,
    copied_opt: ?*usize,
) callconv(.c) u32 {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    const dst: [*]u8 = @ptrCast(buf_opt orelse return nt.NX_PTR_ERROR);
    const out_copied = copied_opt orelse return nt.NX_PTR_ERROR;
    const prepend = pkt.nx_packet_prepend_ptr orelse {
        out_copied.* = 0;
        return nt.NX_SUCCESS;
    };
    const off: usize = @intCast(offset);
    const total: usize = @intCast(pkt.nx_packet_length);
    if (pkt.nx_packet_data_end) |end| {
        if (@intFromPtr(prepend) > @intFromPtr(end) or total > @intFromPtr(end) - @intFromPtr(prepend)) {
            out_copied.* = 0;
            return nt.NX_SIZE_ERROR;
        }
    }
    if (off >= total) {
        out_copied.* = 0;
        return nt.NX_SUCCESS;
    }
    const take: usize = @min(total - off, @as(usize, @intCast(buf_len)));
    @memcpy(dst[0..take], prepend[off .. off + take]);
    out_copied.* = @intCast(take);
    return nt.NX_SUCCESS;
}

pub fn nx_packet_data_retrieve(
    pkt_opt: ?*const nt.NxPacket,
    buf_opt: ?*anyopaque,
    copied_opt: ?*usize,
) callconv(.c) u32 {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    return nx_packet_data_extract_offset(pkt, 0, buf_opt, pkt.nx_packet_length, copied_opt);
}

pub export fn _nxe_packet_data_retrieve(
    pkt_opt: ?*const nt.NxPacket,
    buf_opt: ?*anyopaque,
    copied_opt: ?*usize,
) callconv(.c) u32 {
    return nx_packet_data_retrieve(pkt_opt, buf_opt, copied_opt);
}

pub export fn nx_packet_length_get(pkt_opt: ?*const nt.NxPacket, length_opt: ?*usize) callconv(.c) u32 {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    const out = length_opt orelse return nt.NX_PTR_ERROR;
    out.* = pkt.nx_packet_length;
    return nt.NX_SUCCESS;
}

test "net_pool create, allocate, append, extract, release" {
    var mem: [8192]u8 align(8) = @splat(0);
    var pool: nt.NxPacketPool = .{};
    try std.testing.expectEqual(nt.NX_SUCCESS, _nxe_packet_pool_create(&pool, null, 1536, &mem, mem.len, @sizeOf(nt.NxPacketPool)));
    try std.testing.expect(pool.nx_packet_pool_total >= 4);

    var pkt_opt: ?*nt.NxPacket = null;
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_allocate(&pool, &pkt_opt, 0, nt.NX_NO_WAIT));
    const pkt = pkt_opt orelse return error.OutOfMemory;

    const msg = "hello-netx";
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_data_append(pkt, msg.ptr, msg.len, &pool, nt.NX_NO_WAIT));
    var len: usize = 0;
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_length_get(pkt, &len));
    try std.testing.expectEqual(@as(usize, msg.len), len);

    var out: [16]u8 = @splat(0);
    var copied: usize = 0;
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_data_retrieve(pkt, &out, &copied));
    try std.testing.expectEqualSlices(u8, msg, out[0..@intCast(copied)]);

    var rel_ptr: ?*nt.NxPacket = pkt;
    try std.testing.expectEqual(nt.NX_SUCCESS, _nxe_packet_release(&rel_ptr));
    try std.testing.expect(rel_ptr == null);
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_pool_delete(&pool));
}

test "net_pool concurrent allocate and release preserves freelist integrity" {
    if (comptime builtin.os.tag == .freestanding or builtin.single_threaded) return;
    const Ctx = struct {
        pool: *nt.NxPacketPool,
        failed: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
        ops: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        fn worker(self: *@This(), tid: u8) void {
            var i: usize = 0;
            while (i < 500) : (i += 1) {
                var pkt_opt: ?*nt.NxPacket = null;
                const st = nx_packet_allocate(self.pool, &pkt_opt, 0, nt.NX_NO_WAIT);
                if (st == nt.NX_NO_PACKET) {
                    std.atomic.spinLoopHint();
                    continue;
                }
                if (st != nt.NX_SUCCESS or pkt_opt == null) {
                    self.failed.store(true, .release);
                    return;
                }
                const pkt = pkt_opt.?;
                const stamp = [_]u8{ tid, @truncate(i) };
                if (nx_packet_data_append(pkt, &stamp[0], stamp.len, self.pool, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
                    self.failed.store(true, .release);
                    _ = nx_packet_release(pkt);
                    return;
                }
                var out: [4]u8 = @splat(0);
                var copied: usize = 0;
                if (nx_packet_data_retrieve(pkt, &out, &copied) != nt.NX_SUCCESS or
                    copied != stamp.len or out[0] != stamp[0] or out[1] != stamp[1])
                {
                    self.failed.store(true, .release);
                    _ = nx_packet_release(pkt);
                    return;
                }
                if (nx_packet_release(pkt) != nt.NX_SUCCESS) {
                    self.failed.store(true, .release);
                    return;
                }
                _ = self.ops.fetchAdd(1, .monotonic);
            }
        }
    };
    var mem: [64 * 256]u8 align(8) = @splat(0);
    var pool: nt.NxPacketPool = .{};
    try std.testing.expectEqual(nt.NX_SUCCESS, _nx_packet_pool_create(&pool, null, 128, &mem, mem.len));
    const total = pool.nx_packet_pool_total;
    var ctx = Ctx{ .pool = &pool };
    var threads: [4]std.Thread = undefined;
    for (&threads, 0..) |*t, idx| t.* = try std.Thread.spawn(.{}, Ctx.worker, .{ &ctx, @as(u8, @intCast(idx + 1)) });
    for (&threads) |*t| t.join();
    try std.testing.expect(!ctx.failed.load(.acquire));
    try std.testing.expect(ctx.ops.load(.monotonic) > 0);
    try std.testing.expectEqual(total, pool.nx_packet_pool_available);
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_pool_delete(&pool));
}

test "net_pool rejects alignUp overflow payload size and corrupted packet length" {
    var mem: [2048]u8 align(8) = @splat(0);
    var pool: nt.NxPacketPool = .{};
    try std.testing.expectEqual(
        nt.NX_SIZE_ERROR,
        _nx_packet_pool_create(&pool, null, std.math.maxInt(usize) - k_headroom, &mem, mem.len),
    );
    try std.testing.expectEqual(nt.NX_SUCCESS, _nx_packet_pool_create(&pool, null, 64, &mem, mem.len));
    var pkt_opt: ?*nt.NxPacket = null;
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_allocate(&pool, &pkt_opt, 0, nt.NX_NO_WAIT));
    const pkt = pkt_opt orelse return error.OutOfMemory;
    pkt.nx_packet_length = 4096;
    var out: [16]u8 = @splat(0);
    var copied: usize = 99;
    try std.testing.expectEqual(nt.NX_SIZE_ERROR, nx_packet_data_extract_offset(pkt, 0, &out, out.len, &copied));
    try std.testing.expectEqual(@as(usize, 0), copied);
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_release(pkt));
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_pool_delete(&pool));
}
