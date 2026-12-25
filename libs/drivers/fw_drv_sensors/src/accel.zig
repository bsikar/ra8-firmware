//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! STMicro LIS2DTW12TR 3-axis accelerometer I2C driver (`0x18` on `I2C_SENS`).
//! Provides signed milli-g decoding, a dead-band hysteresis orientation state
//! machine (`portrait`, `landscape_cw`, `portrait_inv`, `landscape_ccw`
//! matching `fw_drv_display.blit` 0/90/180/270 deg), and pure-integer
//! free-fall drop / high-G shock detection.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_addr: u7 = 0x18;
pub const expected_who_am_i: u8 = 0x44;

/// ST LIS2DTW12 register map.
pub const reg = struct {
    pub const out_t_l: u8 = 0x0D;
    pub const out_t_h: u8 = 0x0E;
    pub const who_am_i: u8 = 0x0F;
    pub const ctrl1: u8 = 0x20;
    pub const ctrl2: u8 = 0x21;
    pub const ctrl6: u8 = 0x25;
    pub const status: u8 = 0x27;
    pub const out_x_l: u8 = 0x28;
};

pub const Error = bus.BusError || bus.GpioError || error{
    UnexpectedWhoAmI,
    InvalidConfig,
};

pub const FullScale = enum(u2) {
    g2 = 0,
    g4 = 1,
    g8 = 2,
    g16 = 3,

    /// Sensitivity in micro-g per 14-bit LSB (high-performance mode).
    pub fn ugPerLsb(self: FullScale) i32 {
        return switch (self) {
            .g2 => 244,
            .g4 => 488,
            .g8 => 976,
            .g16 => 1952,
        };
    }
};

pub const Odr = enum(u4) {
    power_down = 0,
    hz1_6 = 1,
    hz12_5 = 2,
    hz25 = 3,
    hz50 = 4,
    hz100 = 5,
    hz200 = 6,
};

pub const Config = struct {
    odr: Odr = .hz50,
    full_scale: FullScale = .g4,
    high_performance: bool = true,
    low_noise: bool = true,
    bdu: bool = true,
};

/// 3-axis acceleration sample in milli-g (`1000 mg = 1 g`).
pub const SampleMg = struct {
    x_mg: i32,
    y_mg: i32,
    z_mg: i32,

    /// Squared magnitude in `mg^2` (pure integer, zero `sqrt`/float).
    pub fn magnitudeSq(self: SampleMg) u64 {
        const x: i64 = self.x_mg;
        const y: i64 = self.y_mg;
        const z: i64 = self.z_mg;
        return @intCast(x * x + y * y + z * z);
    }
};

/// Display orientations matching `fw_drv_display.blit` 0/90/180/270 deg rotations.
pub const Orientation = enum(u2) {
    portrait = 0,
    landscape_cw = 1,
    portrait_inv = 2,
    landscape_ccw = 3,

    pub fn rotationDeg(self: Orientation) u16 {
        return switch (self) {
            .portrait => 0,
            .landscape_cw => 90,
            .portrait_inv => 180,
            .landscape_ccw => 270,
        };
    }
};

pub const OrientationConfig = struct {
    /// Dominant X/Y gravity component required to enter an orientation (mg).
    enter_axis_mg: i32 = 650,
    /// Minimum margin between dominant and orthogonal axes to avoid diagonal chatter (mg).
    deadband_mg: i32 = 250,
    /// If `|z_mg| > flat_z_threshold_mg`, hold current orientation (flat on desk).
    flat_z_threshold_mg: i32 = 850,
    /// Continuous dwell time before committing a new orientation (ms).
    hold_ms: u32 = 350,
};

/// Dead-band hysteresis 4-way orientation state machine.
pub const OrientationTracker = struct {
    cfg: OrientationConfig = .{},
    current: Orientation = .portrait,
    pending: ?Orientation = null,
    pending_since_ms: u64 = 0,
    locked: bool = false,

    pub fn init(cfg: OrientationConfig, initial: Orientation) OrientationTracker {
        return .{
            .cfg = cfg,
            .current = initial,
        };
    }

    fn absI32(v: i32) i32 {
        return if (v < 0) -v else v;
    }

    fn classifyCandidate(self: OrientationTracker, s: SampleMg) ?Orientation {
        if (absI32(s.z_mg) > self.cfg.flat_z_threshold_mg) return null;
        const ax = absI32(s.x_mg);
        const ay = absI32(s.y_mg);

        if (ay >= self.cfg.enter_axis_mg and ay - ax >= self.cfg.deadband_mg) {
            return if (s.y_mg >= 0) .portrait else .portrait_inv;
        }
        if (ax >= self.cfg.enter_axis_mg and ax - ay >= self.cfg.deadband_mg) {
            return if (s.x_mg >= 0) .landscape_cw else .landscape_ccw;
        }
        return null;
    }

    /// Feed one sample at `now_ms`. Returns the new `Orientation` only when it changes.
    pub fn update(self: *OrientationTracker, s: SampleMg, now_ms: u64) ?Orientation {
        if (self.locked) {
            self.pending = null;
            return null;
        }
        const cand = self.classifyCandidate(s) orelse {
            self.pending = null;
            return null;
        };
        if (cand == self.current) {
            self.pending = null;
            return null;
        }
        if (self.pending) |p| {
            if (p != cand) {
                self.pending = cand;
                self.pending_since_ms = now_ms;
                return null;
            }
            if (now_ms -| self.pending_since_ms >= self.cfg.hold_ms) {
                self.current = cand;
                self.pending = null;
                return cand;
            }
            return null;
        }
        self.pending = cand;
        self.pending_since_ms = now_ms;
        return null;
    }
};

pub const MotionEvent = enum(u8) {
    none = 0,
    freefall_drop = 1,
    shock_impact = 2,
    drop_then_impact = 3,
};

pub const ShockConfig = struct {
    /// Total acceleration below this threshold indicates free-fall (mg).
    freefall_threshold_mg: u32 = 350,
    /// Minimum sustained free-fall duration to emit `.freefall_drop` (ms).
    freefall_min_ms: u32 = 120,
    /// High-G acceleration spike indicating shock/impact (mg).
    shock_threshold_mg: u32 = 3500,
    /// Window after a free-fall drop in which an impact upgrades to `.drop_then_impact`.
    impact_after_drop_window_ms: u32 = 1000,
};

/// Pure-integer free-fall drop and shock impact detector.
pub const ShockDetector = struct {
    cfg: ShockConfig = .{},
    in_freefall: bool = false,
    freefall_start_ms: u64 = 0,
    freefall_emitted: bool = false,
    last_drop_ms: ?u64 = null,
    drop_count: u32 = 0,
    shock_count: u32 = 0,

    pub fn update(self: *ShockDetector, s: SampleMg, now_ms: u64) MotionEvent {
        const mag2 = s.magnitudeSq();
        const ff_sq: u64 = @as(u64, self.cfg.freefall_threshold_mg) * self.cfg.freefall_threshold_mg;
        const shock_sq: u64 = @as(u64, self.cfg.shock_threshold_mg) * self.cfg.shock_threshold_mg;

        if (mag2 >= shock_sq) {
            self.in_freefall = false;
            self.freefall_emitted = false;
            self.shock_count +|= 1;
            if (self.last_drop_ms) |drop_t| {
                if (now_ms -| drop_t <= self.cfg.impact_after_drop_window_ms) {
                    self.last_drop_ms = null;
                    return .drop_then_impact;
                }
            }
            return .shock_impact;
        }

        if (mag2 <= ff_sq) {
            if (!self.in_freefall) {
                self.in_freefall = true;
                self.freefall_start_ms = now_ms;
                self.freefall_emitted = false;
                return .none;
            }
            if (!self.freefall_emitted and (now_ms -| self.freefall_start_ms >= self.cfg.freefall_min_ms)) {
                self.freefall_emitted = true;
                self.last_drop_ms = now_ms;
                self.drop_count +|= 1;
                return .freefall_drop;
            }
            return .none;
        }

        self.in_freefall = false;
        self.freefall_emitted = false;
        return .none;
    }
};

/// Decode 14-bit left-justified LIS2DTW12 signed axis word into milli-g.
pub fn decodeAxisMg(raw_le: u16, fs: FullScale) i32 {
    const signed_16: i16 = @bitCast(raw_le);
    const counts_14: i32 = @as(i32, signed_16 >> 2);
    return @divTrunc(counts_14 * fs.ugPerLsb(), 1000);
}

/// Encode milli-g into 14-bit left-justified LIS2DTW12 signed axis word (for tests).
pub fn encodeAxisRaw(mg: i32, fs: FullScale) u16 {
    const counts_14: i32 = @divTrunc(mg * 1000, fs.ugPerLsb());
    const clamped: i16 = @intCast(std.math.clamp(counts_14, -8192, 8191));
    return @bitCast(clamped << 2);
}

pub const Lis2dtw12 = struct {
    i2c: bus.I2cBus,
    clock: bus.Clock,
    addr: u7 = default_addr,
    fs: FullScale = .g4,
    orientation: OrientationTracker = .{},
    shock: ShockDetector = .{},

    pub fn init(i2c: bus.I2cBus, clock: bus.Clock, addr: u7) Lis2dtw12 {
        return .{
            .i2c = i2c,
            .clock = clock,
            .addr = addr,
        };
    }

    pub fn verifyWhoAmI(self: Lis2dtw12) Error!void {
        const id = try self.i2c.readReg8(self.addr, reg.who_am_i);
        if (id != expected_who_am_i) return Error.UnexpectedWhoAmI;
    }

    pub fn configure(self: *Lis2dtw12, cfg: Config) Error!void {
        self.fs = cfg.full_scale;
        const ctrl1: u8 = (@as(u8, @backingInt(cfg.odr)) << 4) |
            (if (cfg.high_performance) @as(u8, 0b01 << 2) else 0);
        const ctrl2: u8 = (if (cfg.bdu) @as(u8, 1 << 3) else 0) | (1 << 2); // IF_ADD_INC
        const ctrl6: u8 = (@as(u8, @backingInt(cfg.full_scale)) << 4) |
            (if (cfg.low_noise) @as(u8, 1 << 2) else 0);

        try self.i2c.writeReg8(self.addr, reg.ctrl2, ctrl2);
        try self.i2c.writeReg8(self.addr, reg.ctrl6, ctrl6);
        try self.i2c.writeReg8(self.addr, reg.ctrl1, ctrl1);
    }

    pub fn readSampleMg(self: Lis2dtw12) Error!SampleMg {
        var raw: [6]u8 = undefined;
        try self.i2c.readBytes(self.addr, reg.out_x_l, &raw);
        const rx = std.mem.readInt(u16, raw[0..2], .little);
        const ry = std.mem.readInt(u16, raw[2..4], .little);
        const rz = std.mem.readInt(u16, raw[4..6], .little);
        return .{
            .x_mg = decodeAxisMg(rx, self.fs),
            .y_mg = decodeAxisMg(ry, self.fs),
            .z_mg = decodeAxisMg(rz, self.fs),
        };
    }

    pub const PollResult = struct {
        sample: SampleMg,
        new_orientation: ?Orientation,
        motion: MotionEvent,
    };

    pub fn poll(self: *Lis2dtw12) Error!PollResult {
        const s = try self.readSampleMg();
        const now = self.clock.nowMs();
        return .{
            .sample = s,
            .new_orientation = self.orientation.update(s, now),
            .motion = self.shock.update(s, now),
        };
    }
};

test "lis2dtw12 verifies WHO_AM_I, configures FS/ODR, and decodes signed milli-g axes" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.setReg8(reg.who_am_i, expected_who_am_i);

    var clk = mock.MockClock{};
    var acc = Lis2dtw12.init(m.interface(), clk.interface(), default_addr);
    try acc.verifyWhoAmI();
    try acc.configure(.{ .odr = .hz50, .full_scale = .g4 });

    dev.setReg16Le(reg.out_x_l + 0, encodeAxisRaw(-1000, .g4));
    dev.setReg16Le(reg.out_x_l + 2, encodeAxisRaw(500, .g4));
    dev.setReg16Le(reg.out_x_l + 4, encodeAxisRaw(250, .g4));

    const s = try acc.readSampleMg();
    try std.testing.expect(s.x_mg <= -995 and s.x_mg >= -1005);
    try std.testing.expect(s.y_mg >= 495 and s.y_mg <= 505);
    try std.testing.expect(s.z_mg >= 245 and s.z_mg <= 255);

    dev.setReg8(reg.who_am_i, 0x00);
    try std.testing.expectError(Error.UnexpectedWhoAmI, acc.verifyWhoAmI());
}

test "lis2dtw12 orientation tracker enforces dead-band hysteresis, flat rejection, and 0/90/180/270 deg mapping" {
    var tr = OrientationTracker.init(.{ .hold_ms = 300 }, .portrait);
    try std.testing.expectEqual(@as(u16, 0), Orientation.portrait.rotationDeg());
    try std.testing.expectEqual(@as(u16, 90), Orientation.landscape_cw.rotationDeg());
    try std.testing.expectEqual(@as(u16, 180), Orientation.portrait_inv.rotationDeg());
    try std.testing.expectEqual(@as(u16, 270), Orientation.landscape_ccw.rotationDeg());

    // Flat on desk (z = 980 mg) -> holds portrait even if slight tilt exists.
    try std.testing.expectEqual(@as(?Orientation, null), tr.update(.{ .x_mg = 700, .y_mg = 0, .z_mg = 980 }, 100));

    // Diagonal ambiguity (x=700, y=600 -> diff 100 < 250 deadband) -> ignored.
    try std.testing.expectEqual(@as(?Orientation, null), tr.update(.{ .x_mg = 700, .y_mg = 600, .z_mg = 100 }, 200));

    // Clean tilt to landscape_cw (+X) held >= 300 ms -> commits landscape_cw (90 deg).
    try std.testing.expectEqual(@as(?Orientation, null), tr.update(.{ .x_mg = 950, .y_mg = 100, .z_mg = 100 }, 300));
    try std.testing.expectEqual(@as(?Orientation, null), tr.update(.{ .x_mg = 950, .y_mg = 100, .z_mg = 100 }, 599));
    try std.testing.expectEqual(@as(?Orientation, .landscape_cw), tr.update(.{ .x_mg = 950, .y_mg = 100, .z_mg = 100 }, 600));
    try std.testing.expectEqual(Orientation.landscape_cw, tr.current);

    // Rotation lock blocks portrait_inv transition.
    tr.locked = true;
    try std.testing.expectEqual(@as(?Orientation, null), tr.update(.{ .x_mg = 0, .y_mg = -980, .z_mg = 50 }, 1000));
    try std.testing.expectEqual(@as(?Orientation, null), tr.update(.{ .x_mg = 0, .y_mg = -980, .z_mg = 50 }, 2000));
    try std.testing.expectEqual(Orientation.landscape_cw, tr.current);
}

test "lis2dtw12 shock detector detects free-fall drop followed by impact and standalone shocks" {
    var det = ShockDetector{};

    // Sustained free-fall (< 350 mg) for 120 ms emits freefall_drop.
    try std.testing.expectEqual(MotionEvent.none, det.update(.{ .x_mg = 80, .y_mg = 60, .z_mg = 90 }, 1000));
    try std.testing.expectEqual(MotionEvent.none, det.update(.{ .x_mg = 50, .y_mg = 40, .z_mg = 60 }, 1119));
    try std.testing.expectEqual(MotionEvent.freefall_drop, det.update(.{ .x_mg = 50, .y_mg = 40, .z_mg = 60 }, 1120));
    try std.testing.expectEqual(@as(u32, 1), det.drop_count);

    // Impact within 1000 ms upgrades to drop_then_impact.
    try std.testing.expectEqual(MotionEvent.drop_then_impact, det.update(.{ .x_mg = 3600, .y_mg = 1000, .z_mg = 500 }, 1350));
    try std.testing.expectEqual(@as(u32, 1), det.shock_count);

    // Standalone shock later emits shock_impact.
    try std.testing.expectEqual(MotionEvent.shock_impact, det.update(.{ .x_mg = 0, .y_mg = 3800, .z_mg = 0 }, 4000));
    try std.testing.expectEqual(@as(u32, 2), det.shock_count);
}
