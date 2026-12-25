//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig stuck-register and stuck-interrupt fault detector for I2C/GPIO
//! sensors (`TT21100`, `OPT4001`, `LIS2DTW12`, `DRV5032`).
//!
//! Detects silent sensor wedging that still ACKs on I2C (zero `BusError`):
//! - Bus rail stuck low (all-`0x00`) or stuck high (all-`0xFF`)
//! - Frozen OPT4001 4-bit sample counter across consecutive polls
//! - Frozen bit-identical 3-axis accelerometer readings across N consecutive polls
//! - Stuck-asserted interrupt GPIO line exceeding `int_stuck_ms`
//! - Hysteretic recovery requiring `recovery_ok_threshold` clean observations

const std = @import("std");
const als = @import("als.zig");

pub const FaultKind = enum(u8) {
    none = 0,
    bus_stuck_low_zero = 1,
    bus_stuck_high_ff = 2,
    frozen_sample = 3,
    frozen_counter = 4,
    out_of_range = 5,
    interrupt_stuck = 6,
    id_mismatch = 7,
};

pub const Config = struct {
    /// Consecutive all-0x00 or all-0xFF reads before latching a rail-stuck fault.
    stuck_rail_threshold: u16 = 3,
    /// Consecutive bit-identical samples before latching `.frozen_sample`.
    frozen_sample_threshold: u16 = 12,
    /// Consecutive identical OPT4001 4-bit rolling counters before latching `.frozen_counter`.
    frozen_counter_threshold: u16 = 4,
    /// Consecutive sustained overload/out-of-range reads before latching `.out_of_range`.
    out_of_range_threshold: u16 = 6,
    /// Continuous interrupt assertion duration before latching `.interrupt_stuck` (ms).
    int_stuck_ms: u32 = 2000,
    /// Consecutive clean observations required to clear an active fault.
    recovery_ok_threshold: u16 = 2,
};

/// Per-sensor stuck-register and stuck-IRQ fault detector.
pub const StuckRegisterDetector = struct {
    cfg: Config = .{},
    active_fault: FaultKind = .none,
    total_faults: u32 = 0,
    last_fault_ms: u64 = 0,

    zero_rail_streak: u16 = 0,
    ff_rail_streak: u16 = 0,
    out_of_range_streak: u16 = 0,
    recovery_ok_streak: u16 = 0,

    has_prev_hash: bool = false,
    prev_sample_hash: u64 = 0,
    frozen_sample_streak: u16 = 0,

    has_prev_counter: bool = false,
    prev_counter: u4 = 0,
    frozen_counter_streak: u16 = 0,

    int_asserted: bool = false,
    int_asserted_since_ms: u64 = 0,

    pub fn isFaulted(self: StuckRegisterDetector) bool {
        return self.active_fault != .none;
    }

    pub fn reset(self: *StuckRegisterDetector) void {
        const cfg = self.cfg;
        self.* = .{ .cfg = cfg };
    }

    fn latchFault(self: *StuckRegisterDetector, kind: FaultKind, now_ms: u64) FaultKind {
        self.recovery_ok_streak = 0;
        if (self.active_fault != kind) {
            self.active_fault = kind;
            self.total_faults +|= 1;
            self.last_fault_ms = now_ms;
            return kind;
        }
        return .none;
    }

    fn recordClean(self: *StuckRegisterDetector) void {
        self.zero_rail_streak = 0;
        self.ff_rail_streak = 0;
        self.out_of_range_streak = 0;
        if (self.active_fault != .none) {
            self.recovery_ok_streak +|= 1;
            if (self.recovery_ok_streak >= self.cfg.recovery_ok_threshold) {
                self.active_fault = .none;
                self.recovery_ok_streak = 0;
            }
        }
    }

    fn fnv1a64(bytes: []const u8) u64 {
        var h: u64 = 0xcbf29ce484222325;
        for (bytes) |b| {
            h ^= b;
            h *%= 0x100000001b3;
        }
        return h;
    }

    /// Observe raw register bytes read from an I2C peripheral.
    /// Returns a non-`.none` `FaultKind` on the tick a new fault latches.
    pub fn observeRawBytes(self: *StuckRegisterDetector, bytes: []const u8, now_ms: u64) FaultKind {
        if (bytes.len == 0) return .none;

        const all_zero = std.mem.allEqual(u8, bytes, 0x00);
        const all_ff = std.mem.allEqual(u8, bytes, 0xFF);
        if (all_zero) {
            self.zero_rail_streak +|= 1;
            self.ff_rail_streak = 0;
            if (self.zero_rail_streak >= self.cfg.stuck_rail_threshold) {
                return self.latchFault(.bus_stuck_low_zero, now_ms);
            }
            return .none;
        }
        if (all_ff) {
            self.ff_rail_streak +|= 1;
            self.zero_rail_streak = 0;
            if (self.ff_rail_streak >= self.cfg.stuck_rail_threshold) {
                return self.latchFault(.bus_stuck_high_ff, now_ms);
            }
            return .none;
        }

        self.zero_rail_streak = 0;
        self.ff_rail_streak = 0;

        const h = fnv1a64(bytes);
        if (self.has_prev_hash and h == self.prev_sample_hash) {
            self.frozen_sample_streak +|= 1;
            if (self.frozen_sample_streak >= self.cfg.frozen_sample_threshold) {
                return self.latchFault(.frozen_sample, now_ms);
            }
            return .none;
        }
        self.has_prev_hash = true;
        self.prev_sample_hash = h;
        self.frozen_sample_streak = 1;
        self.recordClean();
        return .none;
    }

    /// Observe a decoded `OPT4001` ALS sample: checks rolling 4-bit sample
    /// counter stall (`counter` must advance each conversion) and sustained overload.
    pub fn observeAlsSample(self: *StuckRegisterDetector, sample: als.Sample, now_ms: u64) FaultKind {
        if (sample.exponent == 0xF and sample.mantissa == 0xFFFFF) {
            self.ff_rail_streak +|= 1;
            if (self.ff_rail_streak >= self.cfg.stuck_rail_threshold) {
                return self.latchFault(.bus_stuck_high_ff, now_ms);
            }
            return .none;
        }
        if (sample.overload) {
            self.out_of_range_streak +|= 1;
            if (self.out_of_range_streak >= self.cfg.out_of_range_threshold) {
                return self.latchFault(.out_of_range, now_ms);
            }
            return .none;
        }
        self.out_of_range_streak = 0;

        if (self.has_prev_counter and sample.counter == self.prev_counter) {
            self.frozen_counter_streak +|= 1;
            if (self.frozen_counter_streak >= self.cfg.frozen_counter_threshold) {
                return self.latchFault(.frozen_counter, now_ms);
            }
            return .none;
        }
        self.has_prev_counter = true;
        self.prev_counter = sample.counter;
        self.frozen_counter_streak = 1;
        self.recordClean();
        return .none;
    }

    /// Observe raw 3-axis accelerometer values (`OUT_X/Y/Z` or `SampleMg` tuple):
    /// flags all-zero / saturated rails or bit-identical frozen MEMS readings.
    pub fn observeAccelAxes(self: *StuckRegisterDetector, x: i32, y: i32, z: i32, now_ms: u64) FaultKind {
        if (x == 0 and y == 0 and z == 0) {
            self.zero_rail_streak +|= 1;
            self.ff_rail_streak = 0;
            if (self.zero_rail_streak >= self.cfg.stuck_rail_threshold) {
                return self.latchFault(.bus_stuck_low_zero, now_ms);
            }
            return .none;
        }
        if ((x == -1 and y == -1 and z == -1) or
            (x == std.math.maxInt(i16) and y == std.math.maxInt(i16) and z == std.math.maxInt(i16)))
        {
            self.ff_rail_streak +|= 1;
            self.zero_rail_streak = 0;
            if (self.ff_rail_streak >= self.cfg.stuck_rail_threshold) {
                return self.latchFault(.bus_stuck_high_ff, now_ms);
            }
            return .none;
        }

        var buf: [12]u8 = undefined;
        std.mem.writeInt(i32, buf[0..4], x, .little);
        std.mem.writeInt(i32, buf[4..8], y, .little);
        std.mem.writeInt(i32, buf[8..12], z, .little);
        return self.observeRawBytes(&buf, now_ms);
    }

    /// Observe an active-low/high interrupt pin assertion state to detect wedged IRQs.
    pub fn observeInterruptLine(self: *StuckRegisterDetector, asserted: bool, now_ms: u64) FaultKind {
        if (!asserted) {
            self.int_asserted = false;
            if (self.active_fault == .interrupt_stuck) {
                self.recordClean();
            }
            return .none;
        }
        if (!self.int_asserted) {
            self.int_asserted = true;
            self.int_asserted_since_ms = now_ms;
            return .none;
        }
        if (now_ms -| self.int_asserted_since_ms >= self.cfg.int_stuck_ms) {
            return self.latchFault(.interrupt_stuck, now_ms);
        }
        return .none;
    }

    /// Explicitly record a `WHO_AM_I` / `DEVICE_ID` drift check failure.
    pub fn observeIdCheck(self: *StuckRegisterDetector, ok: bool, now_ms: u64) FaultKind {
        if (!ok) return self.latchFault(.id_mismatch, now_ms);
        if (self.active_fault == .id_mismatch) self.recordClean();
        return .none;
    }
};

test "StuckRegisterDetector catches stuck-zero, stuck-FF rails, and recovers hysteretically" {
    var det = StuckRegisterDetector{ .cfg = .{
        .stuck_rail_threshold = 3,
        .recovery_ok_threshold = 2,
    } };
    const zeros = [_]u8{ 0, 0, 0, 0 };
    const ones = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF };
    const good1 = [_]u8{ 0x12, 0x34, 0x56, 0x78 };
    const good2 = [_]u8{ 0x12, 0x34, 0x56, 0x79 };

    try std.testing.expectEqual(FaultKind.none, det.observeRawBytes(&zeros, 10));
    try std.testing.expectEqual(FaultKind.none, det.observeRawBytes(&zeros, 20));
    try std.testing.expectEqual(FaultKind.bus_stuck_low_zero, det.observeRawBytes(&zeros, 30));
    try std.testing.expect(det.isFaulted());

    // Single clean read is not enough (recovery_ok_threshold = 2).
    try std.testing.expectEqual(FaultKind.none, det.observeRawBytes(&good1, 40));
    try std.testing.expect(det.isFaulted());
    try std.testing.expectEqual(FaultKind.none, det.observeRawBytes(&good2, 50));
    try std.testing.expect(!det.isFaulted());

    // Stuck-high 0xFF bus.
    _ = det.observeRawBytes(&ones, 60);
    _ = det.observeRawBytes(&ones, 70);
    try std.testing.expectEqual(FaultKind.bus_stuck_high_ff, det.observeRawBytes(&ones, 80));
    try std.testing.expectEqual(@as(u32, 2), det.total_faults);
}

test "StuckRegisterDetector catches frozen OPT4001 counter and frozen accel axes" {
    var als_det = StuckRegisterDetector{ .cfg = .{ .frozen_counter_threshold = 3 } };
    const s_stuck = als.Sample{
        .exponent = 2,
        .mantissa = 1000,
        .counter = 5,
        .milli_lux = 1750,
        .lux = 1,
        .overload = false,
    };
    try std.testing.expectEqual(FaultKind.none, als_det.observeAlsSample(s_stuck, 100));
    try std.testing.expectEqual(FaultKind.none, als_det.observeAlsSample(s_stuck, 200));
    try std.testing.expectEqual(FaultKind.frozen_counter, als_det.observeAlsSample(s_stuck, 300));

    var acc_det = StuckRegisterDetector{ .cfg = .{ .frozen_sample_threshold = 4 } };
    try std.testing.expectEqual(FaultKind.none, acc_det.observeAccelAxes(12, -4, 998, 10));
    try std.testing.expectEqual(FaultKind.none, acc_det.observeAccelAxes(12, -4, 998, 20));
    try std.testing.expectEqual(FaultKind.none, acc_det.observeAccelAxes(12, -4, 998, 30));
    try std.testing.expectEqual(FaultKind.frozen_sample, acc_det.observeAccelAxes(12, -4, 998, 40));
}

test "StuckRegisterDetector catches stuck-asserted interrupt line and clears on release" {
    var det = StuckRegisterDetector{ .cfg = .{
        .int_stuck_ms = 500,
        .recovery_ok_threshold = 1,
    } };
    try std.testing.expectEqual(FaultKind.none, det.observeInterruptLine(true, 1000));
    try std.testing.expectEqual(FaultKind.none, det.observeInterruptLine(true, 1400));
    try std.testing.expectEqual(FaultKind.interrupt_stuck, det.observeInterruptLine(true, 1500));
    try std.testing.expect(det.isFaulted());

    try std.testing.expectEqual(FaultKind.none, det.observeInterruptLine(false, 1600));
    try std.testing.expect(!det.isFaulted());
}
