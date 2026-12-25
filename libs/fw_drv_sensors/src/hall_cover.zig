//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Magnetic Hall cover sensor driver (`DRV5032FADBZR` on `COVER_INT_N` /
//! `P412` / `IRQ20-DS`). Provides asymmetric hysteresis debounce and clean
//! sleep-on-close / wake-on-open edge events with glitch suppression.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const Error = bus.GpioError || error{
    InvalidConfig,
    NotSynced,
};

pub const CoverState = enum(u1) {
    open = 0,
    closed = 1,
};

pub const CoverEvent = enum(u8) {
    none = 0,
    opened_wake = 1,
    closed_sleep = 2,
};

pub const Config = struct {
    /// Active-low `COVER_INT_N` (`LOW` = magnet detected / folio cover closed).
    closed_is_low: bool = true,
    /// Stable duration required before asserting cover closed (suppresses passing magnets).
    close_debounce_ms: u32 = 60,
    /// Stable duration required before asserting cover open (fast wake response).
    open_debounce_ms: u32 = 40,
    /// Minimum dwell time after a committed transition before accepting the opposite edge.
    hysteresis_guard_ms: u32 = 100,
};

pub const HallCover = struct {
    pin: bus.GpioPin,
    clock: bus.Clock,
    cfg: Config,
    synced: bool = false,
    state: CoverState = .open,
    raw_state: CoverState = .open,
    raw_changed_ms: u64 = 0,
    last_transition_ms: u64 = 0,
    open_count: u32 = 0,
    close_count: u32 = 0,
    glitches_filtered: u32 = 0,

    pub fn init(pin: bus.GpioPin, clock: bus.Clock, cfg: Config) Error!HallCover {
        if (cfg.close_debounce_ms == 0 or cfg.open_debounce_ms == 0) {
            return Error.InvalidConfig;
        }
        return .{
            .pin = pin,
            .clock = clock,
            .cfg = cfg,
        };
    }

    fn readRawState(self: HallCover) bus.GpioError!CoverState {
        const level = try self.pin.read();
        const is_closed = if (self.cfg.closed_is_low) level == .low else level == .high;
        return if (is_closed) .closed else .open;
    }

    /// Synchronize initial physical cover state at boot without emitting a spurious edge event.
    pub fn syncInitial(self: *HallCover) Error!CoverState {
        const now = self.clock.nowMs();
        const raw = try self.readRawState();
        self.state = raw;
        self.raw_state = raw;
        self.raw_changed_ms = now;
        self.last_transition_ms = now;
        self.synced = true;
        return raw;
    }

    pub fn isClosed(self: HallCover) bool {
        return self.state == .closed;
    }

    /// Poll `COVER_INT_N`, applying asymmetric debounce and post-transition hysteresis.
    pub fn poll(self: *HallCover) Error!CoverEvent {
        if (!self.synced) return Error.NotSynced;

        const now = self.clock.nowMs();
        const raw = try self.readRawState();

        if (raw != self.raw_state) {
            if (self.raw_state != self.state) {
                self.glitches_filtered +|= 1;
            }
            self.raw_state = raw;
            self.raw_changed_ms = now;
            return .none;
        }

        if (raw == self.state) return .none;

        const debounce_req: u32 = if (raw == .closed)
            self.cfg.close_debounce_ms
        else
            self.cfg.open_debounce_ms;

        if (now -| self.raw_changed_ms < debounce_req) return .none;
        if (now -| self.last_transition_ms < self.cfg.hysteresis_guard_ms) return .none;

        self.state = raw;
        self.last_transition_ms = now;
        if (raw == .closed) {
            self.close_count +|= 1;
            return .closed_sleep;
        }
        self.open_count +|= 1;
        return .opened_wake;
    }
};

test "hall_cover syncs initial state, filters magnet glitches, and emits asymmetric open/close events" {
    var pin = mock.MockGpio{ .level = .high };
    var clk = mock.MockClock{ .now_ms = 500 };

    var cover = try HallCover.init(pin.interface(), clk.interface(), .{
        .close_debounce_ms = 60,
        .open_debounce_ms = 40,
        .hysteresis_guard_ms = 100,
    });
    try std.testing.expectError(Error.NotSynced, cover.poll());
    try std.testing.expectEqual(CoverState.open, try cover.syncInitial());

    // Brief 30 ms magnetic brush (< 60 ms close debounce) must be filtered.
    pin.level = .low;
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    clk.advance(30);
    pin.level = .high;
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    try std.testing.expectEqual(@as(u32, 1), cover.glitches_filtered);
    try std.testing.expect(!cover.isClosed());

    // Sustained close >= 60 ms (and >= 100 ms past initial sync) emits closed_sleep.
    clk.advance(100);
    pin.level = .low;
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    clk.advance(59);
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    clk.advance(1);
    try std.testing.expectEqual(CoverEvent.closed_sleep, try cover.poll());
    try std.testing.expect(cover.isClosed());
    try std.testing.expectEqual(@as(u32, 1), cover.close_count);

    // Immediate reopen inside 100 ms hysteresis guard is held off until guard expires.
    pin.level = .high;
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    clk.advance(50);
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    clk.advance(50);
    try std.testing.expectEqual(CoverEvent.opened_wake, try cover.poll());
    try std.testing.expect(!cover.isClosed());
    try std.testing.expectEqual(@as(u32, 1), cover.open_count);
}

test "hall_cover rejects zero debounce and supports active-high polarity" {
    var pin = mock.MockGpio{ .level = .high };
    var clk = mock.MockClock{};
    try std.testing.expectError(Error.InvalidConfig, HallCover.init(pin.interface(), clk.interface(), .{ .close_debounce_ms = 0 }));

    var cover = try HallCover.init(pin.interface(), clk.interface(), .{ .closed_is_low = false });
    try std.testing.expectEqual(CoverState.closed, try cover.syncInitial());
    try std.testing.expect(cover.isClosed());
}
