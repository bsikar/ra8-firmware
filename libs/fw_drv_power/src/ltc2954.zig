//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Analog Devices LTC2954ITS8-1 pushbutton on/off controller interface.
//! Manages active-low `INT#` (`POWER_BUTTON_N`) debounce, active-low `KILL#`
//! (`POWER_KILL_N`) boot power hold, clean soft-shutdown handshake with
//! safety timeout fallback, and an irreversible critical shutdown latch.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const Error = bus.GpioError || error{
    InvalidConfig,
    NotRunning,
    NotShuttingDown,
    KillLatched,
};

pub const Config = struct {
    /// Minimum stable press/release duration before state change is accepted.
    debounce_ms: u32 = 30,
    /// Continuous press duration that triggers a soft-shutdown request.
    long_press_ms: u32 = 2000,
    /// Maximum time allowed for soft-shutdown cleanup before asserting `KILL#`.
    shutdown_timeout_ms: u32 = 5000,
    /// Minimum `KILL#` assertion hold time (ms) per LTC2954 `t_KILL(MIN)`.
    min_kill_pulse_ms: u32 = 50,
};

pub const State = enum {
    uninitialized,
    running,
    shutdown_requested,
    killed,
};

pub const Event = enum {
    none,
    short_press,
    long_press_shutdown,
    shutdown_timeout_kill,
    critical_kill,
};

pub const Ltc2954 = struct {
    int_n: bus.GpioPin,
    kill_n: bus.GpioPin,
    clock: bus.Clock,
    cfg: Config,
    state: State = .uninitialized,
    debounced_pressed: bool = false,
    raw_last_pressed: bool = false,
    raw_change_ms: u64 = 0,
    press_start_ms: u64 = 0,
    long_press_fired: bool = false,
    shutdown_start_ms: u64 = 0,

    pub fn init(int_n: bus.GpioPin, kill_n: bus.GpioPin, clock: bus.Clock, cfg: Config) Error!Ltc2954 {
        if (cfg.debounce_ms == 0 or cfg.long_press_ms <= cfg.debounce_ms or cfg.shutdown_timeout_ms == 0) {
            return Error.InvalidConfig;
        }
        return .{
            .int_n = int_n,
            .kill_n = kill_n,
            .clock = clock,
            .cfg = cfg,
        };
    }

    /// Drive `KILL#` HIGH during boot within `t_KILL_BLANK` (512 ms) to latch
    /// system power ON. Fails with `KillLatched` if shutdown already latched.
    pub fn latchPowerOn(self: *Ltc2954) Error!void {
        if (self.state == .killed) return Error.KillLatched;
        try self.kill_n.write(.high);
        const now = self.clock.nowMs();
        const pressed = try self.int_n.isLow();
        self.raw_last_pressed = pressed;
        self.debounced_pressed = pressed;
        self.raw_change_ms = now;
        self.press_start_ms = now;
        self.long_press_fired = false;
        self.state = .running;
    }

    pub fn isKillLatched(self: Ltc2954) bool {
        return self.state == .killed;
    }

    pub fn isButtonPressed(self: Ltc2954) bool {
        return self.debounced_pressed;
    }

    /// Initiate a software-driven clean shutdown handshake.
    pub fn requestSoftShutdown(self: *Ltc2954) Error!void {
        if (self.state == .killed) return Error.KillLatched;
        if (self.state != .running) return Error.NotRunning;
        self.shutdown_start_ms = self.clock.nowMs();
        self.state = .shutdown_requested;
    }

    /// Cancel an in-progress soft shutdown before `confirmShutdownReady()`.
    pub fn cancelSoftShutdown(self: *Ltc2954) Error!void {
        if (self.state == .killed) return Error.KillLatched;
        if (self.state != .shutdown_requested) return Error.NotShuttingDown;
        self.state = .running;
    }

    /// Complete the soft-shutdown handshake by latching `KILL#` LOW.
    pub fn confirmShutdownReady(self: *Ltc2954) Error!void {
        if (self.state == .killed) return Error.KillLatched;
        if (self.state != .shutdown_requested) return Error.NotShuttingDown;
        try self.assertKillLatch();
    }

    /// Immediately cut power (`KILL# = LOW`) for critical thermal/battery faults.
    /// Once engaged, `KILL#` remains irreversibly latched LOW.
    pub fn triggerCriticalShutdown(self: *Ltc2954) Error!Event {
        try self.assertKillLatch();
        return .critical_kill;
    }

    fn assertKillLatch(self: *Ltc2954) Error!void {
        self.state = .killed;
        try self.kill_n.write(.low);
        if (self.cfg.min_kill_pulse_ms > 0) {
            self.clock.delayMs(self.cfg.min_kill_pulse_ms);
        }
    }

    /// Poll `INT#` button debounce and shutdown watchdog timeout.
    pub fn poll(self: *Ltc2954) Error!Event {
        if (self.state == .killed) {
            try self.kill_n.write(.low);
            return .none;
        }
        if (self.state == .uninitialized) return Error.NotRunning;

        const now = self.clock.nowMs();

        if (self.state == .shutdown_requested) {
            if (now -| self.shutdown_start_ms >= self.cfg.shutdown_timeout_ms) {
                try self.assertKillLatch();
                return .shutdown_timeout_kill;
            }
        }

        const raw_pressed = try self.int_n.isLow();
        if (raw_pressed != self.raw_last_pressed) {
            self.raw_last_pressed = raw_pressed;
            self.raw_change_ms = now;
        }

        if (raw_pressed != self.debounced_pressed and (now -| self.raw_change_ms >= self.cfg.debounce_ms)) {
            self.debounced_pressed = raw_pressed;
            if (raw_pressed) {
                self.press_start_ms = now;
                self.long_press_fired = false;
            } else {
                const emitted_long = self.long_press_fired;
                self.long_press_fired = false;
                if (!emitted_long and self.state == .running) {
                    return .short_press;
                }
            }
        }

        if (self.debounced_pressed and !self.long_press_fired and self.state == .running) {
            if (now -| self.press_start_ms >= self.cfg.long_press_ms) {
                self.long_press_fired = true;
                self.shutdown_start_ms = now;
                self.state = .shutdown_requested;
                return .long_press_shutdown;
            }
        }

        return .none;
    }
};

test "ltc2954 latches power on boot, filters glitches, and emits short press" {
    var int_pin = mock.MockGpio{ .level = .high };
    var kill_pin = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{ .now_ms = 10 };

    var drv = try Ltc2954.init(int_pin.interface(), kill_pin.interface(), clk.interface(), .{
        .debounce_ms = 30,
        .long_press_ms = 2000,
        .shutdown_timeout_ms = 5000,
        .min_kill_pulse_ms = 50,
    });
    try drv.latchPowerOn();
    try std.testing.expectEqual(bus.GpioLevel.high, kill_pin.level);
    try std.testing.expectEqual(State.running, drv.state);

    int_pin.level = .low;
    try std.testing.expectEqual(Event.none, try drv.poll());
    clk.advance(15);
    int_pin.level = .high;
    try std.testing.expectEqual(Event.none, try drv.poll());
    try std.testing.expect(!drv.isButtonPressed());

    int_pin.level = .low;
    try std.testing.expectEqual(Event.none, try drv.poll());
    clk.advance(30);
    try std.testing.expectEqual(Event.none, try drv.poll());
    try std.testing.expect(drv.isButtonPressed());

    clk.advance(100);
    int_pin.level = .high;
    try std.testing.expectEqual(Event.none, try drv.poll());
    clk.advance(30);
    try std.testing.expectEqual(Event.short_press, try drv.poll());
    try std.testing.expect(!drv.isButtonPressed());
}

test "ltc2954 long press triggers clean soft-shutdown handshake and KILL# latch" {
    var int_pin = mock.MockGpio{ .level = .high };
    var kill_pin = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{ .now_ms = 0 };

    var drv = try Ltc2954.init(int_pin.interface(), kill_pin.interface(), clk.interface(), .{});
    try drv.latchPowerOn();

    int_pin.level = .low;
    _ = try drv.poll();
    clk.advance(30);
    _ = try drv.poll();
    clk.advance(1999);
    try std.testing.expectEqual(Event.none, try drv.poll());
    clk.advance(1);
    try std.testing.expectEqual(Event.long_press_shutdown, try drv.poll());
    try std.testing.expectEqual(State.shutdown_requested, drv.state);
    try std.testing.expectEqual(bus.GpioLevel.high, kill_pin.level);

    try drv.confirmShutdownReady();
    try std.testing.expect(drv.isKillLatched());
    try std.testing.expectEqual(bus.GpioLevel.low, kill_pin.level);
    try std.testing.expectEqual(@as(u64, 50), clk.total_delayed_ms);

    try std.testing.expectError(Error.KillLatched, drv.latchPowerOn());
    try std.testing.expectError(Error.KillLatched, drv.cancelSoftShutdown());
    try std.testing.expectEqual(Event.none, try drv.poll());
    try std.testing.expectEqual(bus.GpioLevel.low, kill_pin.level);
}

test "ltc2954 forces KILL# latch if soft-shutdown handshake times out" {
    var int_pin = mock.MockGpio{ .level = .high };
    var kill_pin = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{ .now_ms = 100 };

    var drv = try Ltc2954.init(int_pin.interface(), kill_pin.interface(), clk.interface(), .{
        .shutdown_timeout_ms = 1000,
    });
    try drv.latchPowerOn();
    try drv.requestSoftShutdown();

    try drv.cancelSoftShutdown();
    try std.testing.expectEqual(State.running, drv.state);

    try drv.requestSoftShutdown();
    clk.advance(999);
    try std.testing.expectEqual(Event.none, try drv.poll());
    clk.advance(1);
    try std.testing.expectEqual(Event.shutdown_timeout_kill, try drv.poll());
    try std.testing.expect(drv.isKillLatched());
    try std.testing.expectEqual(bus.GpioLevel.low, kill_pin.level);
}

test "ltc2954 triggerCriticalShutdown immediately latches KILL# LOW" {
    var int_pin = mock.MockGpio{ .level = .high };
    var kill_pin = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{};

    var drv = try Ltc2954.init(int_pin.interface(), kill_pin.interface(), clk.interface(), .{});
    try drv.latchPowerOn();
    try std.testing.expectEqual(Event.critical_kill, try drv.triggerCriticalShutdown());
    try std.testing.expect(drv.isKillLatched());
    try std.testing.expectEqual(bus.GpioLevel.low, kill_pin.level);
}

test "ltc2954 rejects invalid debounce/timeout configuration" {
    var int_pin = mock.MockGpio{};
    var kill_pin = mock.MockGpio{};
    var clk = mock.MockClock{};
    try std.testing.expectError(Error.InvalidConfig, Ltc2954.init(int_pin.interface(), kill_pin.interface(), clk.interface(), .{
        .debounce_ms = 0,
    }));
    try std.testing.expectError(Error.InvalidConfig, Ltc2954.init(int_pin.interface(), kill_pin.interface(), clk.interface(), .{
        .debounce_ms = 500,
        .long_press_ms = 500,
    }));
}
