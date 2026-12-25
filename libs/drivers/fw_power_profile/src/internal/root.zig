//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Accumulator core of the power profiler, with no C types and no hooks.
//! The exported API in `../fw_power_profile_abi.zig` owns the module-static
//! instance, the `ra8_err_t` mapping, and the GPIO/clock function pointers;
//! everything here is pure bookkeeping over timestamps the caller supplies.

const std = @import("std");

/// Capacity of the accumulator array (`k_ra8_power_profile_max_regions`).
pub const max_regions: u8 = 16;

/// Per-region accumulator, laid out exactly as
/// `fw_power_profile_region_stats_t`.
pub const RegionStats = extern struct {
    entries: u64 = 0,
    exits: u64 = 0,
    total_time_us: u64 = 0,
    last_enter_us: u64 = 0,
    is_open: bool = false,
};

/// Aggregate snapshot, laid out exactly as `fw_power_profile_stats_t`.
pub const Stats = extern struct {
    regions: [max_regions]RegionStats = @splat(.{}),
};

/// Outcome of `markExit`, mapped to `ra8_err_t` by the exported API.
const ExitOutcome = enum {
    /// A matching `markEnter` was open and its span was accumulated.
    closed,
    /// No enter was outstanding: the exit is counted, nothing accumulated.
    unmatched,
};

/// Bookkeeping for one profiler instance.
pub const Profiler = struct {
    stats: Stats = .{},

    /// True when `region` addresses a slot inside the accumulator array.
    pub fn inRange(region: u8) bool {
        return region < max_regions;
    }

    /// Count an entry into `region` and stamp it with `now_us`.
    ///
    /// An enter over an already-open region overwrites the open timestamp,
    /// matching the documented C behaviour: the entries counter still moves,
    /// so the imbalance stays visible in the snapshot.
    pub fn markEnter(self: *Profiler, region: u8, now_us: u64) void {
        std.debug.assert(inRange(region));
        const slot = &self.stats.regions[region];
        slot.entries +|= 1;
        slot.last_enter_us = now_us;
        slot.is_open = true;
    }

    /// Count an exit from `region` and fold the closed span into the total.
    ///
    /// A non-monotonic clock (`now_us` before the open timestamp) contributes
    /// nothing rather than wrapping the accumulator, which is what the C
    /// implementation's `now >= last_enter_us` guard did.
    pub fn markExit(self: *Profiler, region: u8, now_us: u64) ExitOutcome {
        std.debug.assert(inRange(region));
        const slot = &self.stats.regions[region];
        slot.exits +|= 1;
        if (!slot.is_open) return .unmatched;
        if (now_us >= slot.last_enter_us) {
            slot.total_time_us +|= now_us - slot.last_enter_us;
        }
        slot.is_open = false;
        return .closed;
    }

    /// Drop every accumulator back to its initial value.
    pub fn reset(self: *Profiler) void {
        self.stats = .{};
    }
};

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const implementation = @import("root.zig");

    test "enter stamps the open timestamp and counts the entry" {
        var profiler: implementation.Profiler = .{};
        profiler.markEnter(0, 1_000);

        const slot = profiler.stats.regions[0];
        try std.testing.expectEqual(@as(u64, 1), slot.entries);
        try std.testing.expectEqual(@as(u64, 1_000), slot.last_enter_us);
        try std.testing.expect(slot.is_open);
    }

    test "exit closes the span and folds the delta into the total" {
        var profiler: implementation.Profiler = .{};
        profiler.markEnter(2, 500);
        try std.testing.expectEqual(ExitOutcome.closed, profiler.markExit(2, 850));

        const slot = profiler.stats.regions[2];
        try std.testing.expectEqual(@as(u64, 350), slot.total_time_us);
        try std.testing.expectEqual(@as(u64, 1), slot.exits);
        try std.testing.expect(!slot.is_open);
    }

    test "exit without a matching enter is reported and accumulates nothing" {
        var profiler: implementation.Profiler = .{};
        try std.testing.expectEqual(ExitOutcome.unmatched, profiler.markExit(4, 900));

        const slot = profiler.stats.regions[4];
        try std.testing.expectEqual(@as(u64, 0), slot.entries);
        try std.testing.expectEqual(@as(u64, 1), slot.exits);
        try std.testing.expectEqual(@as(u64, 0), slot.total_time_us);
    }

    test "a second enter overwrites the open stamp but keeps counting entries" {
        var profiler: implementation.Profiler = .{};
        profiler.markEnter(1, 100);
        profiler.markEnter(1, 400);
        try std.testing.expectEqual(ExitOutcome.closed, profiler.markExit(1, 600));

        const slot = profiler.stats.regions[1];
        try std.testing.expectEqual(@as(u64, 2), slot.entries);
        try std.testing.expectEqual(@as(u64, 1), slot.exits);
        try std.testing.expectEqual(@as(u64, 200), slot.total_time_us);
    }

    test "a backwards clock contributes nothing instead of wrapping" {
        var profiler: implementation.Profiler = .{};
        profiler.markEnter(3, 1_000);
        try std.testing.expectEqual(ExitOutcome.closed, profiler.markExit(3, 900));

        const slot = profiler.stats.regions[3];
        try std.testing.expectEqual(@as(u64, 0), slot.total_time_us);
        try std.testing.expect(!slot.is_open);
    }

    test "spans accumulate across repeated pairs" {
        var profiler: implementation.Profiler = .{};
        profiler.markEnter(0, 0);
        _ = profiler.markExit(0, 150);
        profiler.markEnter(0, 1_000);
        _ = profiler.markExit(0, 1_200);

        try std.testing.expectEqual(@as(u64, 350), profiler.stats.regions[0].total_time_us);
    }

    test "regions are independent" {
        var profiler: implementation.Profiler = .{};
        profiler.markEnter(0, 10);
        profiler.markEnter(5, 20);
        _ = profiler.markExit(0, 40);

        try std.testing.expectEqual(@as(u64, 30), profiler.stats.regions[0].total_time_us);
        try std.testing.expect(profiler.stats.regions[5].is_open);
        try std.testing.expectEqual(@as(u64, 0), profiler.stats.regions[5].total_time_us);
    }

    test "reset clears every accumulator" {
        var profiler: implementation.Profiler = .{};
        profiler.markEnter(7, 10);
        _ = profiler.markExit(7, 60);
        profiler.reset();

        for (profiler.stats.regions) |slot| {
            try std.testing.expectEqual(@as(u64, 0), slot.entries);
            try std.testing.expectEqual(@as(u64, 0), slot.exits);
            try std.testing.expectEqual(@as(u64, 0), slot.total_time_us);
            try std.testing.expect(!slot.is_open);
        }
    }

    test "range predicate matches the static array bound" {
        try std.testing.expect(implementation.Profiler.inRange(0));
        try std.testing.expect(implementation.Profiler.inRange(implementation.max_regions - 1));
        try std.testing.expect(!implementation.Profiler.inRange(implementation.max_regions));
        try std.testing.expect(!implementation.Profiler.inRange(255));
    }

    test "total_time_us saturates instead of overflowing u64" {
        var profiler: implementation.Profiler = .{};
        const near_max = std.math.maxInt(u64) - 10;
        profiler.markEnter(1, 0);
        try std.testing.expectEqual(ExitOutcome.closed, profiler.markExit(1, near_max));
        try std.testing.expectEqual(near_max, profiler.stats.regions[1].total_time_us);

        profiler.markEnter(1, 100);
        try std.testing.expectEqual(ExitOutcome.closed, profiler.markExit(1, 200));
        try std.testing.expectEqual(std.math.maxInt(u64), profiler.stats.regions[1].total_time_us);
    }

    test "entry and exit counters saturate at max u64 without wrapping" {
        var profiler: implementation.Profiler = .{};
        profiler.stats.regions[3].entries = std.math.maxInt(u64);
        profiler.stats.regions[3].exits = std.math.maxInt(u64);
        profiler.markEnter(3, 10);
        try std.testing.expectEqual(std.math.maxInt(u64), profiler.stats.regions[3].entries);
        try std.testing.expectEqual(ExitOutcome.closed, profiler.markExit(3, 10));
        try std.testing.expectEqual(std.math.maxInt(u64), profiler.stats.regions[3].exits);
        try std.testing.expectEqual(@as(u64, 0), profiler.stats.regions[3].total_time_us);
    }

    test "non-monotonic exit closes region without accumulating negative span" {
        var profiler: implementation.Profiler = .{};
        profiler.markEnter(15, 5_000);
        try std.testing.expectEqual(ExitOutcome.closed, profiler.markExit(15, 4_999));
        try std.testing.expectEqual(@as(u64, 0), profiler.stats.regions[15].total_time_us);
        try std.testing.expect(!profiler.stats.regions[15].is_open);
    }

    test "all 16 regions accumulate independently up to upper boundary" {
        var profiler: implementation.Profiler = .{};
        for (0..implementation.max_regions) |i| {
            const id: u8 = @intCast(i);
            profiler.markEnter(id, 100 * i);
            try std.testing.expectEqual(ExitOutcome.closed, profiler.markExit(id, 100 * i + i + 1));
        }
        for (0..implementation.max_regions) |i| {
            try std.testing.expectEqual(@as(u64, i + 1), profiler.stats.regions[i].total_time_us);
            try std.testing.expectEqual(@as(u64, 1), profiler.stats.regions[i].entries);
            try std.testing.expectEqual(@as(u64, 1), profiler.stats.regions[i].exits);
        }
    }
};
