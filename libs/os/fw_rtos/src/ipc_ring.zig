//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding, zero-allocation, cache-line-aligned lock-free SPSC IPC ring
//! and bidirectional dual-core channel for RA8D2 CPU0 (Cortex-M85) <-> CPU1
//! (Cortex-M33) shared-SRAM communication (`RA8FW-1753`).
//!
//! Aligns with `docs/DUAL_CORE.md` shared-SRAM mailbox topology (`0x2210_0000`)
//! using acquire/release atomic ordering and wrapping 32-bit indices so
//! `0xFFFF_FFFF -> 0` wraparound remains strictly linearizable.

const std = @import("std");
const cfg_mod = @import("config.zig");

/// Cortex-M85 D-Cache line size (bytes); isolates producer head from consumer tail.
pub const cache_line_bytes: usize = 32;

inline fn crossCoreBarrier() void {
    if (comptime cfg_mod.is_armv8m_target) {
        asm volatile ("dmb ish" ::: .{ .memory = true });
    }
}

/// Lock-free Single-Producer / Single-Consumer bounded ring buffer.
/// `capacity_pow2` must be a power of two >= 2.
pub fn SpscRing(comptime T: type, comptime capacity_pow2: usize) type {
    comptime {
        if (capacity_pow2 < 2 or (capacity_pow2 & (capacity_pow2 - 1)) != 0) {
            @compileError("SpscRing capacity_pow2 must be a power of two >= 2");
        }
        if (capacity_pow2 > (@as(usize, 1) << 30)) {
            @compileError("SpscRing capacity_pow2 exceeds 32-bit index headroom");
        }
    }

    const mask: u32 = @intCast(capacity_pow2 - 1);
    const cap_u32: u32 = @intCast(capacity_pow2);

    return struct {
        const Self = @This();

        /// Monotonic wrapping write index (mutated exclusively by producer).
        head: std.atomic.Value(u32) align(cache_line_bytes) = std.atomic.Value(u32).init(0),
        /// Monotonic wrapping read index (mutated exclusively by consumer).
        tail: std.atomic.Value(u32) align(cache_line_bytes) = std.atomic.Value(u32).init(0),
        /// Fixed-size slot storage in shared SRAM.
        slots: [capacity_pow2]T align(cache_line_bytes) = undefined,

        pub fn init() Self {
            return .{};
        }

        pub fn capacity() usize {
            return capacity_pow2;
        }

        /// Reset indices (caller must ensure both producer and consumer are quiescent).
        pub fn reset(self: *Self) void {
            self.head.store(0, .release);
            self.tail.store(0, .release);
            crossCoreBarrier();
        }

        /// Pre-seed wrapping indices for deterministic 32-bit rollover testing.
        pub fn setQuiescentIndices(self: *Self, head_val: u32, tail_val: u32) void {
            self.head.store(head_val, .release);
            self.tail.store(tail_val, .release);
            crossCoreBarrier();
        }

        /// Approximate number of queued elements (linearizable snapshot).
        pub fn len(self: *const Self) u32 {
            // Load tail before head so concurrent consumer advances cannot cause
            // `h -% t` to underflow to `0xFFFF_FFFF`.
            const t = self.tail.load(.acquire);
            const h = self.head.load(.acquire);
            return @min(h -% t, cap_u32);
        }

        pub fn freeSpace(self: *const Self) u32 {
            return cap_u32 -| self.len();
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.len() == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.len() >= cap_u32;
        }

        /// Producer-side non-blocking enqueue. Returns `false` if ring is full.
        pub fn tryPush(self: *Self, item: T) bool {
            const h = self.head.load(.monotonic);
            const t = self.tail.load(.acquire);
            if ((h -% t) >= cap_u32) return false;
            self.slots[h & mask] = item;
            crossCoreBarrier();
            self.head.store(h +% 1, .release);
            return true;
        }

        /// Consumer-side non-blocking dequeue. Returns `null` if ring is empty.
        pub fn tryPop(self: *Self) ?T {
            const t = self.tail.load(.monotonic);
            const h = self.head.load(.acquire);
            if (h == t) return null;
            const item = self.slots[t & mask];
            crossCoreBarrier();
            self.tail.store(t +% 1, .release);
            return item;
        }

        /// Batch enqueue; returns number of items actually pushed.
        pub fn tryPushSlice(self: *Self, items: []const T) usize {
            const h = self.head.load(.monotonic);
            const t = self.tail.load(.acquire);
            const avail: usize = @intCast(cap_u32 -| (h -% t));
            const count = @min(items.len, avail);
            var cur = h;
            for (items[0..count]) |item| {
                self.slots[cur & mask] = item;
                cur +%= 1;
            }
            if (count > 0) {
                crossCoreBarrier();
                self.head.store(cur, .release);
            }
            return count;
        }

        /// Batch dequeue; returns number of items actually popped into `out`.
        pub fn tryPopSlice(self: *Self, out: []T) usize {
            const t = self.tail.load(.monotonic);
            const h = self.head.load(.acquire);
            const avail: usize = @intCast(h -% t);
            const count = @min(out.len, avail);
            var cur = t;
            for (out[0..count]) |*dst| {
                dst.* = self.slots[cur & mask];
                cur +%= 1;
            }
            if (count > 0) {
                crossCoreBarrier();
                self.tail.store(cur, .release);
            }
            return count;
        }
    };
}

/// Self-verifying fixed-size IPC message frame for dual-core integrity checks.
pub fn IpcFrame(comptime max_payload: usize) type {
    return struct {
        const Self = @This();

        seq: u32 = 0,
        kind: u16 = 0,
        len: u16 = 0,
        crc32: u32 = 0,
        payload: [max_payload]u8 = @splat(0),

        pub fn init(seq: u32, kind: u16, data: []const u8) Self {
            var frame = Self{
                .seq = seq,
                .kind = kind,
                .len = @intCast(@min(data.len, max_payload)),
            };
            @memcpy(frame.payload[0..frame.len], data[0..frame.len]);
            frame.crc32 = frame.computeCrc();
            return frame;
        }

        pub fn computeCrc(self: *const Self) u32 {
            var h = std.hash.Crc32.init();
            var hdr: [8]u8 = undefined;
            std.mem.writeInt(u32, hdr[0..4], self.seq, .little);
            std.mem.writeInt(u16, hdr[4..6], self.kind, .little);
            std.mem.writeInt(u16, hdr[6..8], self.len, .little);
            h.update(&hdr);
            const n = @min(@as(usize, self.len), max_payload);
            h.update(self.payload[0..n]);
            return h.final();
        }

        pub fn isValid(self: *const Self) bool {
            if (self.len > max_payload) return false;
            return self.crc32 == self.computeCrc();
        }
    };
}

/// Optional cross-core doorbell callback (e.g., RA8 IPC IRQ or NVIC software trigger).
pub const DoorbellFn = *const fn (ctx: ?*anyopaque) void;

/// Bidirectional CPU0 (M85) <-> CPU1 (M33) shared-SRAM IPC channel with
/// coalesced doorbell interrupts and overrun/kick telemetry.
pub fn DualCoreChannel(comptime T: type, comptime capacity_pow2: usize) type {
    const Ring = SpscRing(T, capacity_pow2);
    return struct {
        const Self = @This();

        cpu0_to_cpu1: Ring = Ring.init(),
        cpu1_to_cpu0: Ring = Ring.init(),

        doorbell_to_cpu1: std.atomic.Value(u32) align(cache_line_bytes) = std.atomic.Value(u32).init(0),
        doorbell_to_cpu0: std.atomic.Value(u32) align(cache_line_bytes) = std.atomic.Value(u32).init(0),

        drops_0_to_1: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        drops_1_to_0: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        kicks_to_cpu1: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        kicks_to_cpu0: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

        kick_cpu1_fn: ?DoorbellFn = null,
        kick_cpu1_ctx: ?*anyopaque = null,
        kick_cpu0_fn: ?DoorbellFn = null,
        kick_cpu0_ctx: ?*anyopaque = null,

        pub fn init() Self {
            return .{};
        }

        pub fn attachDoorbells(
            self: *Self,
            kick_cpu1: ?DoorbellFn,
            cpu1_ctx: ?*anyopaque,
            kick_cpu0: ?DoorbellFn,
            cpu0_ctx: ?*anyopaque,
        ) void {
            self.kick_cpu1_fn = kick_cpu1;
            self.kick_cpu1_ctx = cpu1_ctx;
            self.kick_cpu0_fn = kick_cpu0;
            self.kick_cpu0_ctx = cpu0_ctx;
        }

        /// CPU0 sends a message to CPU1 and raises a coalesced doorbell if idle.
        pub fn sendFromCpu0(self: *Self, item: T) bool {
            if (!self.cpu0_to_cpu1.tryPush(item)) {
                _ = self.drops_0_to_1.fetchAdd(1, .monotonic);
                return false;
            }
            if (self.doorbell_to_cpu1.swap(1, .acq_rel) == 0) {
                _ = self.kicks_to_cpu1.fetchAdd(1, .monotonic);
                if (self.kick_cpu1_fn) |f| f(self.kick_cpu1_ctx);
            }
            return true;
        }

        /// CPU1 sends a message to CPU0 and raises a coalesced doorbell if idle.
        pub fn sendFromCpu1(self: *Self, item: T) bool {
            if (!self.cpu1_to_cpu0.tryPush(item)) {
                _ = self.drops_1_to_0.fetchAdd(1, .monotonic);
                return false;
            }
            if (self.doorbell_to_cpu0.swap(1, .acq_rel) == 0) {
                _ = self.kicks_to_cpu0.fetchAdd(1, .monotonic);
                if (self.kick_cpu0_fn) |f| f(self.kick_cpu0_ctx);
            }
            return true;
        }

        /// CPU1 clears its doorbell and drains one message (re-arming and kicking if
        /// a producer raced into the ring while the doorbell was still armed).
        pub fn recvOnCpu1(self: *Self) ?T {
            if (self.cpu0_to_cpu1.tryPop()) |item| {
                if (self.cpu0_to_cpu1.isEmpty()) {
                    self.doorbell_to_cpu1.store(0, .seq_cst);
                    crossCoreBarrier();
                    if (!self.cpu0_to_cpu1.isEmpty()) {
                        if (self.doorbell_to_cpu1.swap(1, .acq_rel) == 0) {
                            _ = self.kicks_to_cpu1.fetchAdd(1, .monotonic);
                            if (self.kick_cpu1_fn) |f| f(self.kick_cpu1_ctx);
                        }
                    }
                }
                return item;
            }
            self.doorbell_to_cpu1.store(0, .seq_cst);
            crossCoreBarrier();
            return self.cpu0_to_cpu1.tryPop();
        }

        /// CPU0 clears its doorbell and drains one message (re-arming and kicking if
        /// a producer raced into the ring while the doorbell was still armed).
        pub fn recvOnCpu0(self: *Self) ?T {
            if (self.cpu1_to_cpu0.tryPop()) |item| {
                if (self.cpu1_to_cpu0.isEmpty()) {
                    self.doorbell_to_cpu0.store(0, .seq_cst);
                    crossCoreBarrier();
                    if (!self.cpu1_to_cpu0.isEmpty()) {
                        if (self.doorbell_to_cpu0.swap(1, .acq_rel) == 0) {
                            _ = self.kicks_to_cpu0.fetchAdd(1, .monotonic);
                            if (self.kick_cpu0_fn) |f| f(self.kick_cpu0_ctx);
                        }
                    }
                }
                return item;
            }
            self.doorbell_to_cpu0.store(0, .seq_cst);
            crossCoreBarrier();
            return self.cpu1_to_cpu0.tryPop();
        }
    };
}
