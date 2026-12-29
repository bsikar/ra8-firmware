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

test "SpscRing 32-bit index rollover across 0xFFFF_FFFF -> 0 stays strictly linearizable" {
    var ring = ipc.SpscRing(u64, 8).init();
    ring.setQuiescentIndices(0xFFFF_FFFC, 0xFFFF_FFFC);

    var next_push: u64 = 1;
    var next_pop: u64 = 1;

    for (0..64) |_| {
        // Fill 5 entries, drain 5 entries repeatedly across u32 rollover.
        for (0..5) |_| {
            try std.testing.expect(ring.tryPush(next_push));
            next_push += 1;
        }
        try std.testing.expectEqual(@as(u32, 5), ring.len());
        try std.testing.expectEqual(@as(u32, 3), ring.freeSpace());

        for (0..5) |_| {
            const got = ring.tryPop() orelse return error.UnexpectedEmpty;
            try std.testing.expectEqual(next_pop, got);
            next_pop += 1;
        }
        try std.testing.expect(ring.isEmpty());
    }
    try std.testing.expectEqual(next_push, next_pop);
}

test "SpscRing batch slice push/pop preserves exact order across wrap boundaries" {
    var ring = ipc.SpscRing(u32, 16).init();
    var seq_in: u32 = 0;
    var seq_out: u32 = 0;
    var batch_in: [7]u32 = undefined;
    var batch_out: [9]u32 = undefined;

    for (0..1000) |_| {
        for (&batch_in) |*v| {
            v.* = seq_in;
            seq_in += 1;
        }
        const pushed = ring.tryPushSlice(&batch_in);
        try std.testing.expectEqual(@as(usize, 7), pushed);

        const popped = ring.tryPopSlice(&batch_out);
        for (batch_out[0..popped]) |v| {
            try std.testing.expectEqual(seq_out, v);
            seq_out += 1;
        }
    }
    while (ring.tryPop()) |v| {
        try std.testing.expectEqual(seq_out, v);
        seq_out += 1;
    }
    try std.testing.expectEqual(seq_in, seq_out);
}

test "multi-threaded full-duplex CPU0 <-> CPU1 lock-free linearizability stress (100k frames)" {
    const total_frames: u32 = 50_000;
    const Channel = ipc.DualCoreChannel(Frame16, 16);
    var ch = Channel.init();
    var cpu1_errors = std.atomic.Value(u32).init(0);

    const Cpu1Worker = struct {
        fn run(channel: *Channel, errs: *std.atomic.Value(u32)) void {
            var expected_seq: u32 = 0;
            while (expected_seq < total_frames) {
                if (channel.recvOnCpu1()) |frame| {
                    if (!frame.isValid() or frame.seq != expected_seq) {
                        _ = errs.fetchAdd(1, .monotonic);
                        return;
                    }
                    // Echo mutated ack frame back to CPU0.
                    var ack_payload: [16]u8 = frame.payload;
                    ack_payload[0] ^= 0x5A;
                    const reply = Frame16.init(frame.seq, frame.kind + 1, &ack_payload);
                    while (!channel.sendFromCpu1(reply)) {
                        std.Thread.yield() catch {};
                    }
                    expected_seq += 1;
                } else {
                    std.Thread.yield() catch {};
                }
            }
        }
    };

    const cpu1_thread = try std.Thread.spawn(.{}, Cpu1Worker.run, .{ &ch, &cpu1_errors });

    var sent_seq: u32 = 0;
    var recv_seq: u32 = 0;

    while (recv_seq < total_frames) {
        if (sent_seq < total_frames and (sent_seq - recv_seq) < 12) {
            var payload: [16]u8 = undefined;
            std.mem.writeInt(u32, payload[0..4], sent_seq, .little);
            std.mem.writeInt(u32, payload[4..8], sent_seq *% 2654435761, .little);
            std.mem.writeInt(u64, payload[8..16], @as(u64, sent_seq) ^ 0xA5A5_5A5A_1234_5678, .little);
            const frame = Frame16.init(sent_seq, 0x10, &payload);
            if (ch.sendFromCpu0(frame)) {
                sent_seq += 1;
            }
        }
        if (ch.recvOnCpu0()) |reply| {
            try std.testing.expect(reply.isValid());
            try std.testing.expectEqual(recv_seq, reply.seq);
            try std.testing.expectEqual(@as(u16, 0x11), reply.kind);
            const expected_b0: u8 = @truncate(recv_seq ^ 0x5A);
            try std.testing.expectEqual(expected_b0, reply.payload[0]);
            recv_seq += 1;
        } else {
            std.Thread.yield() catch {};
        }
    }

    cpu1_thread.join();
    try std.testing.expectEqual(@as(u32, 0), cpu1_errors.load(.acquire));
    try std.testing.expectEqual(total_frames, sent_seq);
    try std.testing.expectEqual(total_frames, recv_seq);
    try std.testing.expect(ch.cpu0_to_cpu1.isEmpty());
    try std.testing.expect(ch.cpu1_to_cpu0.isEmpty());
}

test "interrupt-storm soak with coalesced doorbells, nested ISRs, and RTOS scheduler wakeups" {
    const rtos_cfg = rtos.KernelConfig{
        .max_threads = 8,
        .max_timers = 4,
        .timer_wheel_slots = 16,
        .max_mutexes = 4,
    };
    const Kernel = rtos.Kernel(rtos_cfg);
    const Sem = rtos.Semaphore(rtos_cfg);
    const Channel = ipc.DualCoreChannel(u32, 8);

    const IrqBridge = struct {
        kernel: *Kernel,
        sem: *Sem,
        irq_count: u32 = 0,

        fn onDoorbell(raw_ctx: ?*anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(raw_ctx.?));
            // Simulate nested ISR preemption during doorbell firing.
            self.kernel.enterIsr();
            self.kernel.enterIsr();
            self.irq_count += 1;
            self.sem.releaseFromIsr() catch {};
            self.kernel.exitIsr();
            self.kernel.exitIsr();
        }
    };

    var k0 = Kernel.init();
    var k1 = Kernel.init();
    var sem0 = try Sem.init(&k0, 0, 64);
    var sem1 = try Sem.init(&k1, 0, 64);

    const c0_rx = try k0.createThread(.{ .name = "cpu0_rx", .priority = 4 });
    _ = try k0.createThread(.{ .name = "cpu0_bg", .priority = 20 });
    const c1_rx = try k1.createThread(.{ .name = "cpu1_rx", .priority = 4 });
    _ = try k1.createThread(.{ .name = "cpu1_bg", .priority = 20 });

    _ = try k0.start();
    _ = try k1.start();

    var bridge0 = IrqBridge{ .kernel = &k0, .sem = &sem0 };
    var bridge1 = IrqBridge{ .kernel = &k1, .sem = &sem1 };
    var ch = Channel.init();
    ch.attachDoorbells(IrqBridge.onDoorbell, &bridge1, IrqBridge.onDoorbell, &bridge0);

    var prng = std.Random.DefaultPrng.init(0x1753_50A4_BEEF_1234);
    const rng = prng.random();

    var sent0: u32 = 0;
    var recv1: u32 = 0;
    var sent1: u32 = 0;
    var recv0: u32 = 0;
    var backpressure_events: u32 = 0;

    // 20,000-step interrupt-storm soak with bursty traffic, ring saturation, and spurious IRQs.
    for (0..20_000) |_| {
        // Put high-prio RX threads to sleep waiting on doorbell semaphore when running.
        if (k0.currentThread() == c0_rx and sem0.count() == 0) {
            try sem0.acquire(rtos.config.wait_forever);
        }
        if (k1.currentThread() == c1_rx and sem1.count() == 0) {
            try sem1.acquire(rtos.config.wait_forever);
        }

        // Bursty sends from CPU0 -> CPU1 (up to 10 back-to-back to saturate 8-slot ring).
        const burst0 = rng.intRangeAtMost(u32, 0, 10);
        for (0..burst0) |_| {
            if (ch.sendFromCpu0(sent0)) {
                sent0 += 1;
            } else {
                backpressure_events += 1;
            }
        }

        // Bursty sends from CPU1 -> CPU0.
        const burst1 = rng.intRangeAtMost(u32, 0, 10);
        for (0..burst1) |_| {
            if (ch.sendFromCpu1(sent1)) {
                sent1 += 1;
            } else {
                backpressure_events += 1;
            }
        }

        // Inject occasional spurious doorbell IRQ storms.
        if (rng.intRangeLessThan(u8, 0, 16) == 0) {
            IrqBridge.onDoorbell(&bridge0);
            IrqBridge.onDoorbell(&bridge1);
        }

        // Drain on CPU1 when woken by doorbell (or on poll).
        if (k1.currentThread() == c1_rx or !ch.cpu0_to_cpu1.isEmpty()) {
            while (ch.recvOnCpu1()) |v| {
                try std.testing.expectEqual(recv1, v);
                recv1 += 1;
            }
            while (sem1.tryAcquire()) |_| {} else |_| {}
        }

        // Drain on CPU0 when woken by doorbell (or on poll).
        if (k0.currentThread() == c0_rx or !ch.cpu1_to_cpu0.isEmpty()) {
            while (ch.recvOnCpu0()) |v| {
                try std.testing.expectEqual(recv0, v);
                recv0 += 1;
            }
            while (sem0.tryAcquire()) |_| {} else |_| {}
        }
    }

    // Final drain must conserve 100% of accepted messages.
    while (ch.recvOnCpu1()) |v| {
        try std.testing.expectEqual(recv1, v);
        recv1 += 1;
    }
    while (ch.recvOnCpu0()) |v| {
        try std.testing.expectEqual(recv0, v);
        recv0 += 1;
    }

    try std.testing.expectEqual(sent0, recv1);
    try std.testing.expectEqual(sent1, recv0);
    try std.testing.expect(sent0 > 40_000);
    try std.testing.expect(sent1 > 40_000);
    try std.testing.expect(backpressure_events > 0);
    // Coalescing invariant: doorbell kicks must be strictly fewer than total sent messages!
    try std.testing.expect(ch.kicks_to_cpu1.load(.acquire) < sent0);
    try std.testing.expect(ch.kicks_to_cpu0.load(.acquire) < sent1);
}

test "DualCoreChannel recvOnCpu1 clears stale doorbell and never loses wakeup" {
    const Channel = ipc.DualCoreChannel(u32, 4);
    var kicks: u32 = 0;
    const onKick = struct {
        fn f(ctx: ?*anyopaque) void {
            const p: *u32 = @ptrCast(@alignCast(ctx.?));
            p.* += 1;
        }
    }.f;

    var ch = Channel.init();
    ch.attachDoorbells(onKick, &kicks, null, null);

    // Simulate armed doorbell when ring is empty (e.g. consumer called recv after empty pop).
    ch.doorbell_to_cpu1.store(1, .seq_cst);
    try std.testing.expectEqual(@as(?u32, null), ch.recvOnCpu1());
    // Doorbell must now be cleared so next send wakes CPU1.
    try std.testing.expectEqual(@as(u32, 0), ch.doorbell_to_cpu1.load(.acquire));

    try std.testing.expect(ch.sendFromCpu0(42));
    try std.testing.expectEqual(@as(u32, 1), kicks);
    try std.testing.expectEqual(@as(?u32, 42), ch.recvOnCpu1());
    try std.testing.expectEqual(@as(u32, 0), ch.doorbell_to_cpu1.load(.acquire));
}

const rtos = @import("root.zig");
const ipc = @This();

const Frame16 = ipc.IpcFrame(16);
