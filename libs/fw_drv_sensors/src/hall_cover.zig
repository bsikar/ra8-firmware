//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Magnetic Hall cover sensor driver (`DRV5032FADBZR` on `COVER_INT_N` /
//! `P412` / `IRQ20-DS`). Provides asymmetric hysteresis debounce, clean
//! sleep-on-close / wake-on-open edge events with glitch suppression, and
//! DRV5032 pocket-wake lockout (dark-pocket ALS veto + rapid magnet-chatter
//! backpack rattle suppression).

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
    wake_locked_out = 3,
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
    /// Enable pocket-wake lockout (dark-pocket ALS veto & rapid magnet-chatter suppression).
    pocket_lockout_enabled: bool = false,
    /// Ambient lux at/below which an open transition is treated as inside a dark pocket/bag.
    pocket_dark_lux_max: u32 = 2,
    /// Sustained open hold (ms) that overrides a dark-pocket lockout (0 = require light or manual clear).
    pocket_override_open_ms: u32 = 1500,
    /// Sliding window (ms) for counting rapid magnet-rattle transitions.
    chatter_window_ms: u32 = 3000,
    /// Transitions within `chatter_window_ms` that engage rapid-chatter pocket lockout.
    chatter_max_transitions: u8 = 4,
    /// Duration (ms) that rapid-chatter lockout suppresses wake events.
    chatter_lockout_ms: u32 = 5000,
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

    // Pocket-wake lockout state.
    pocket_locked: bool = false,
    pocket_locked_since_ms: u64 = 0,
    chatter_window_start_ms: u64 = 0,
    chatter_transitions: u8 = 0,
    chatter_lockout_until_ms: u64 = 0,
    pocket_lockouts: u32 = 0,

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
        self.chatter_window_start_ms = now;
        self.chatter_transitions = 0;
        self.chatter_lockout_until_ms = 0;
        self.pocket_locked = false;
        self.synced = true;
        return raw;
    }

    pub fn isClosed(self: HallCover) bool {
        return self.state == .closed;
    }

    /// True while a wake event is currently suppressed by dark-pocket or chatter lockout.
    pub fn isPocketLockedOut(self: HallCover) bool {
        return self.pocket_locked or (self.clock.nowMs() < self.chatter_lockout_until_ms);
    }

    /// Explicitly clear any active pocket-wake / chatter lockout (e.g. power button press).
    pub fn clearPocketLockout(self: *HallCover) void {
        self.pocket_locked = false;
        self.chatter_lockout_until_ms = 0;
        self.chatter_transitions = 0;
    }

    fn recordChatterTransition(self: *HallCover, now: u64) bool {
        if (!self.cfg.pocket_lockout_enabled or self.cfg.chatter_max_transitions == 0) return false;
        if (now -| self.chatter_window_start_ms > self.cfg.chatter_window_ms) {
            self.chatter_window_start_ms = now;
            self.chatter_transitions = 1;
            return false;
        }
        self.chatter_transitions +|= 1;
        if (self.chatter_transitions >= self.cfg.chatter_max_transitions) {
            self.chatter_lockout_until_ms = now + self.cfg.chatter_lockout_ms;
            return true;
        }
        return false;
    }

    /// Poll `COVER_INT_N` without external ambient-lux pocket context.
    pub fn poll(self: *HallCover) Error!CoverEvent {
        return self.pollWithAmbientLux(null);
    }

    /// Poll `COVER_INT_N`, applying asymmetric debounce, post-transition hysteresis,
    /// and optional DRV5032 pocket-wake lockout (dark-pocket ALS veto + rapid-chatter
    /// backpack rattle lockout).
    pub fn pollWithAmbientLux(self: *HallCover, ambient_lux: ?u32) Error!CoverEvent {
        if (!self.synced) return Error.NotSynced;

        const now = self.clock.nowMs();
        const raw = try self.readRawState();

        // While a previous open edge is held in pocket lockout, monitor for unlock or re-close.
        if (self.pocket_locked) {
            if (raw == .closed) {
                if (raw != self.raw_state) {
                    self.raw_state = raw;
                    self.raw_changed_ms = now;
                } else if (now -| self.raw_changed_ms >= self.cfg.close_debounce_ms) {
                    self.pocket_locked = false;
                    self.state = .closed;
                    self.last_transition_ms = now;
                }
                return .none;
            }
            // Cover remains physically open: unlock if chatter expired AND either ambient light
            // rises above dark-pocket threshold or sustained open hold exceeds override timer.
            const chatter_active = now < self.chatter_lockout_until_ms;
            if (!chatter_active) {
                const light_ok = if (ambient_lux) |lux| lux > self.cfg.pocket_dark_lux_max else true;
                const hold_ok = self.cfg.pocket_override_open_ms > 0 and
                    (now -| self.pocket_locked_since_ms >= self.cfg.pocket_override_open_ms);
                if (light_ok or hold_ok) {
                    self.pocket_locked = false;
                    self.state = .open;
                    self.last_transition_ms = now;
                    self.open_count +|= 1;
                    return .opened_wake;
                }
            }
            return .none;
        }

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

        const chatter_tripped = self.recordChatterTransition(now);

        if (raw == .closed) {
            self.state = .closed;
            self.last_transition_ms = now;
            self.close_count +|= 1;
            return .closed_sleep;
        }

        // Opening edge: check pocket-wake lockout conditions before waking the system.
        if (self.cfg.pocket_lockout_enabled) {
            const dark_pocket = if (ambient_lux) |lux| lux <= self.cfg.pocket_dark_lux_max else false;
            const chatter_locked = chatter_tripped or (now < self.chatter_lockout_until_ms);
            if (dark_pocket or chatter_locked) {
                self.pocket_locked = true;
                self.pocket_locked_since_ms = now;
                self.last_transition_ms = now;
                self.pocket_lockouts +|= 1;
                return .wake_locked_out;
            }
        }

        self.state = .open;
        self.last_transition_ms = now;
        self.open_count +|= 1;
        return .opened_wake;
    }
};

test "hall_cover debounces glitches and enforces asymmetric open/close hysteresis" {
    var pin = mock.MockGpio{ .level = .high }; // open
    var clk = mock.MockClock{ .now_ms = 100 };

    var cover = try HallCover.init(pin.interface(), clk.interface(), .{
        .closed_is_low = true,
        .close_debounce_ms = 60,
        .open_debounce_ms = 40,
        .hysteresis_guard_ms = 100,
    });

    try std.testing.expectError(Error.NotSynced, cover.poll());
    try std.testing.expectEqual(CoverState.open, try cover.syncInitial());

    // Passing magnet glitch (30 ms < 60 ms close debounce) is rejected.
    pin.level = .low;
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    clk.advance(30);
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    pin.level = .high;
    try std.testing.expectEqual(CoverEvent.none, try cover.poll());
    try std.testing.expectEqual(@as(u32, 1), cover.glitches_filtered);
    try std.testing.expect(!cover.isClosed());

    // Sustained close >= 60 ms and >= 100 ms since sync commits closed_sleep.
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

test "hall_cover pocket-wake lockout vetoes dark-pocket open until light returns or sustained hold" {
    var pin = mock.MockGpio{ .level = .low }; // closed
    var clk = mock.MockClock{ .now_ms = 1000 };

    var cover = try HallCover.init(pin.interface(), clk.interface(), .{
        .pocket_lockout_enabled = true,
        .pocket_dark_lux_max = 2,
        .pocket_override_open_ms = 1500,
    });
    try std.testing.expectEqual(CoverState.closed, try cover.syncInitial());

    // Cover shifts open in dark pocket (0 lux) -> wake suppressed.
    clk.advance(200);
    pin.level = .high;
    try std.testing.expectEqual(CoverEvent.none, try cover.pollWithAmbientLux(0));
    clk.advance(50);
    try std.testing.expectEqual(CoverEvent.wake_locked_out, try cover.pollWithAmbientLux(0));
    try std.testing.expect(cover.isPocketLockedOut());
    try std.testing.expect(cover.isClosed());
    try std.testing.expectEqual(@as(u32, 1), cover.pocket_lockouts);

    // Cover slides closed again inside pocket without ever waking the system.
    pin.level = .low;
    _ = try cover.pollWithAmbientLux(0);
    clk.advance(70);
    try std.testing.expectEqual(CoverEvent.none, try cover.pollWithAmbientLux(0));
    try std.testing.expect(!cover.pocket_locked);
    try std.testing.expectEqual(@as(u32, 0), cover.open_count);

    // User opens cover in dark bedroom and holds open >= 1500 ms -> intentional override wakes.
    clk.advance(200);
    pin.level = .high;
    _ = try cover.pollWithAmbientLux(1);
    clk.advance(50);
    try std.testing.expectEqual(CoverEvent.wake_locked_out, try cover.pollWithAmbientLux(1));
    clk.advance(1000);
    try std.testing.expectEqual(CoverEvent.none, try cover.pollWithAmbientLux(1));
    clk.advance(500);
    try std.testing.expectEqual(CoverEvent.opened_wake, try cover.pollWithAmbientLux(1));
    try std.testing.expect(!cover.isClosed());
    try std.testing.expectEqual(@as(u32, 1), cover.open_count);
}

test "hall_cover rapid magnet chatter engages lockout and clearPocketLockout releases it" {
    var pin = mock.MockGpio{ .level = .low }; // closed
    var clk = mock.MockClock{ .now_ms = 100 };

    var cover = try HallCover.init(pin.interface(), clk.interface(), .{
        .pocket_lockout_enabled = true,
        .chatter_window_ms = 3000,
        .chatter_max_transitions = 3,
        .chatter_lockout_ms = 4000,
    });
    _ = try cover.syncInitial();

    // 1: open (normal)
    clk.advance(150);
    pin.level = .high;
    _ = try cover.pollWithAmbientLux(200);
    clk.advance(50);
    try std.testing.expectEqual(CoverEvent.opened_wake, try cover.pollWithAmbientLux(200));

    // 2: close (normal)
    clk.advance(150);
    pin.level = .low;
    _ = try cover.pollWithAmbientLux(200);
    clk.advance(70);
    try std.testing.expectEqual(CoverEvent.closed_sleep, try cover.pollWithAmbientLux(200));

    // 3: rapid reopen within chatter_window_ms trips chatter lockout even in bright light!
    clk.advance(150);
    pin.level = .high;
    _ = try cover.pollWithAmbientLux(200);
    clk.advance(50);
    try std.testing.expectEqual(CoverEvent.wake_locked_out, try cover.pollWithAmbientLux(200));
    try std.testing.expect(cover.isPocketLockedOut());

    // Explicit power-button clearPocketLockout() immediately allows wake.
    cover.clearPocketLockout();
    try std.testing.expect(!cover.isPocketLockedOut());
}
