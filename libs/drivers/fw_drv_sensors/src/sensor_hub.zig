//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified zero-heap `SensorHub` composing `TT21100` multi-touch, `DRV5032`
//! Hall cover, `OPT4001` ambient light sensor, and `LIS2DTW12` 3-axis
//! accelerometer into a single `poll(now_ms)` tick emitting semantic OS events
//! with strict per-sensor fault isolation (a dead/NACKing I2C sensor never
//! blocks touch or cover wake/sleep delivery).

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");
const tt21100 = @import("tt21100.zig");
const hall_cover = @import("hall_cover.zig");
const als_mod = @import("als.zig");
const accel_mod = @import("accel.zig");
const als_curve = @import("als_curve.zig");
const motion = @import("motion.zig");
const fault_detector = @import("fault_detector.zig");
const calibration = @import("calibration.zig");

pub const SensorId = enum(u8) {
    touch = 0,
    hall_cover = 1,
    als = 2,
    accel = 3,
};

pub const sensor_count: usize = 4;

pub const TouchSummary = struct {
    count: u8,
    primary_x: u16,
    primary_y: u16,
    palm_rejected: bool,
};

pub const OrientationPayload = struct {
    orientation: accel_mod.Orientation,
    rotation_deg: u16,
};

pub const SensorFaultPayload = struct {
    sensor: SensorId,
    consecutive_errors: u16,
};

pub const StuckFaultPayload = struct {
    sensor: SensorId,
    kind: fault_detector.FaultKind,
};

/// Semantic OS events emitted by `SensorHub.poll(now_ms)`.
pub const HubEvent = union(enum) {
    touch: TouchSummary,
    gesture: tt21100.GestureEvent,
    cover_wake: void,
    cover_sleep: void,
    cover_wake_locked_out: void,
    orientation_changed: OrientationPayload,
    auto_frontlight_target: als_mod.FrontlightTarget,
    drop_impact: accel_mod.MotionEvent,
    tap: motion.TapEvent,
    tilt: motion.TiltDirection,
    sensor_fault: SensorFaultPayload,
    stuck_register_fault: StuckFaultPayload,
};

pub const EventBatch = struct {
    pub const max_events: usize = 16;

    items: [max_events]HubEvent = undefined,
    len: usize = 0,
    overflow_dropped: u16 = 0,

    pub fn push(self: *EventBatch, ev: HubEvent) void {
        if (self.len < max_events) {
            self.items[self.len] = ev;
            self.len += 1;
        } else {
            self.overflow_dropped +|= 1;
        }
    }

    pub fn slice(self: *const EventBatch) []const HubEvent {
        return self.items[0..self.len];
    }
};

pub const SensorHealth = struct {
    faulted: bool = false,
    consecutive_errors: u16 = 0,
    total_errors: u32 = 0,
    last_ok_ms: u64 = 0,
};

pub const HubConfig = struct {
    als_interval_ms: u32 = 250,
    accel_interval_ms: u32 = 20,
    /// Minimum brightness or warmth delta (permille) required to re-emit frontlight targets.
    frontlight_delta_permille: u16 = 15,
    /// Consecutive poll errors before marking a sensor `.faulted` and emitting `.sensor_fault`.
    fault_threshold: u16 = 3,
    /// Automatically power off `TT21100` on cover close and power on on cover open.
    auto_manage_touch_power: bool = true,
    /// Use Phase-3 Weber-Fechner perceptual ALS hysteresis curve instead of legacy policy.
    use_perceptual_curve: bool = false,
    /// Emit Phase-3 tap/tilt motion gesture events from accelerometer samples.
    enable_motion_gestures: bool = false,
    /// Enable Phase-3 stuck-register and stuck-interrupt fault detection.
    enable_stuck_detector: bool = true,
    /// Per-sensor stuck-register fault detector thresholds.
    stuck_detector_cfg: fault_detector.Config = .{},
};

pub const SensorHub = struct {
    touch: *tt21100.Tt21100,
    cover: *hall_cover.HallCover,
    als: *als_mod.Opt4001,
    accel: *accel_mod.Lis2dtw12,
    cal: calibration.SensorCalibration = .{},
    cfg: HubConfig = .{},

    health_table: [sensor_count]SensorHealth = @splat(.{}),
    stuck_detectors: [sensor_count]fault_detector.StuckRegisterDetector = @splat(.{}),
    perceptual_curve: als_curve.PerceptualFrontlightCurve = .{},
    tap_detector: motion.TapDetector = .{},
    tilt_detector: motion.TiltDetector = .{},
    last_ambient_lux: ?u32 = null,
    last_als_poll_ms: u64 = 0,
    als_polled_once: bool = false,
    last_accel_poll_ms: u64 = 0,
    accel_polled_once: bool = false,
    last_fl_valid: bool = false,
    last_fl_target: als_mod.FrontlightTarget = .{
        .brightness_permille = 0,
        .warmth_permille = 0,
        .cool_pwm_permille = 0,
        .warm_pwm_permille = 0,
    },

    pub fn init(
        touch: *tt21100.Tt21100,
        cover: *hall_cover.HallCover,
        als: *als_mod.Opt4001,
        accel: *accel_mod.Lis2dtw12,
        cal: calibration.SensorCalibration,
        cfg: HubConfig,
    ) SensorHub {
        var detectors: [sensor_count]fault_detector.StuckRegisterDetector = undefined;
        for (&detectors) |*d| d.* = .{ .cfg = cfg.stuck_detector_cfg };
        return .{
            .touch = touch,
            .cover = cover,
            .als = als,
            .accel = accel,
            .cal = cal,
            .cfg = cfg,
            .stuck_detectors = detectors,
        };
    }

    pub fn health(self: SensorHub, id: SensorId) SensorHealth {
        return self.health_table[@backingInt(id)];
    }

    pub fn isHealthy(self: SensorHub, id: SensorId) bool {
        const idx = @backingInt(id);
        return !self.health_table[idx].faulted and !self.stuck_detectors[idx].isFaulted();
    }

    pub fn stuckFault(self: SensorHub, id: SensorId) fault_detector.FaultKind {
        return self.stuck_detectors[@backingInt(id)].active_fault;
    }

    fn recordOk(self: *SensorHub, id: SensorId, now_ms: u64) void {
        const slot = &self.health_table[@backingInt(id)];
        slot.faulted = false;
        slot.consecutive_errors = 0;
        slot.last_ok_ms = now_ms;
    }

    fn recordFault(self: *SensorHub, id: SensorId, batch: *EventBatch) void {
        const slot = &self.health_table[@backingInt(id)];
        slot.total_errors +|= 1;
        slot.consecutive_errors +|= 1;
        if (!slot.faulted and slot.consecutive_errors >= self.cfg.fault_threshold) {
            slot.faulted = true;
            batch.push(.{ .sensor_fault = .{
                .sensor = id,
                .consecutive_errors = slot.consecutive_errors,
            } });
        }
    }

    fn absDiffU16(a: u16, b: u16) u16 {
        return if (a >= b) a - b else b - a;
    }

    /// Execute one unified fault-isolated sensor polling tick at `now_ms`.
    pub fn poll(self: *SensorHub, now_ms: u64) EventBatch {
        var batch: EventBatch = .{};

        self.pollCover(now_ms, &batch);
        if (!self.cover.isClosed()) {
            self.pollTouch(now_ms, &batch);
            self.pollAls(now_ms, &batch);
        }
        self.pollAccel(now_ms, &batch);

        return batch;
    }

    fn pollCover(self: *SensorHub, now_ms: u64, batch: *EventBatch) void {
        const ev = self.cover.pollWithAmbientLux(self.last_ambient_lux) catch {
            self.recordFault(.hall_cover, batch);
            return;
        };
        self.recordOk(.hall_cover, now_ms);
        switch (ev) {
            .none => {},
            .opened_wake => {
                if (self.cfg.auto_manage_touch_power and !self.touch.powered) {
                    self.touch.powerOn() catch self.recordFault(.touch, batch);
                }
                batch.push(.cover_wake);
            },
            .closed_sleep => {
                if (self.cfg.auto_manage_touch_power and self.touch.powered) {
                    self.touch.powerOff() catch self.recordFault(.touch, batch);
                }
                batch.push(.cover_sleep);
            },
            .wake_locked_out => {
                batch.push(.cover_wake_locked_out);
            },
        }
    }

    fn pollTouch(self: *SensorHub, now_ms: u64, batch: *EventBatch) void {
        if (!self.touch.powered) return;
        const has_int = self.touch.hasInterrupt() catch {
            self.recordFault(.touch, batch);
            return;
        };
        if (!has_int) return;

        const frame_opt = self.touch.readFrame() catch {
            self.recordFault(.touch, batch);
            return;
        };
        self.recordOk(.touch, now_ms);

        var frame = frame_opt orelse return;
        const w = self.touch.gestures.cfg.panel_width;
        const h = self.touch.gestures.cfg.panel_height;
        for (0..frame.count) |i| {
            const mapped = self.cal.touch.apply(frame.contacts[i].x, frame.contacts[i].y, w, h);
            frame.contacts[i].x = mapped.x;
            frame.contacts[i].y = mapped.y;
        }

        if (frame.count > 0) {
            batch.push(.{ .touch = .{
                .count = frame.count,
                .primary_x = frame.contacts[0].x,
                .primary_y = frame.contacts[0].y,
                .palm_rejected = frame.palm_rejected,
            } });
        }

        const gev = self.touch.gestures.processFrame(frame, now_ms);
        if (gev.kind != .none) {
            batch.push(.{ .gesture = gev });
        }
    }

    fn pollAls(self: *SensorHub, now_ms: u64, batch: *EventBatch) void {
        if (self.als_polled_once and (now_ms -| self.last_als_poll_ms < self.cfg.als_interval_ms)) return;
        self.als_polled_once = true;
        self.last_als_poll_ms = now_ms;

        const sample = self.als.readSample() catch {
            self.recordFault(.als, batch);
            return;
        };
        self.recordOk(.als, now_ms);

        if (self.cfg.enable_stuck_detector) {
            const stuck = self.stuck_detectors[@backingInt(SensorId.als)].observeAlsSample(sample, now_ms);
            if (stuck != .none) {
                batch.push(.{ .stuck_register_fault = .{ .sensor = .als, .kind = stuck } });
            }
        }

        const cal_mlux = self.cal.als.apply(sample.milli_lux);
        const filtered = self.als.ema.update(cal_mlux);
        self.last_ambient_lux = filtered / 1000;

        if (self.cfg.use_perceptual_curve) {
            if (self.perceptual_curve.update(filtered, now_ms)) |target| {
                self.last_fl_valid = true;
                self.last_fl_target = target;
                batch.push(.{ .auto_frontlight_target = target });
            }
            return;
        }

        const target = self.als.auto_fl.computeTarget(filtered);
        const changed = !self.last_fl_valid or
            absDiffU16(target.brightness_permille, self.last_fl_target.brightness_permille) >= self.cfg.frontlight_delta_permille or
            absDiffU16(target.warmth_permille, self.last_fl_target.warmth_permille) >= self.cfg.frontlight_delta_permille;
        if (changed) {
            self.last_fl_valid = true;
            self.last_fl_target = target;
            batch.push(.{ .auto_frontlight_target = target });
        }
    }

    fn pollAccel(self: *SensorHub, now_ms: u64, batch: *EventBatch) void {
        if (self.accel_polled_once and (now_ms -| self.last_accel_poll_ms < self.cfg.accel_interval_ms)) return;
        self.accel_polled_once = true;
        self.last_accel_poll_ms = now_ms;

        const raw_s = self.accel.readSampleMg() catch {
            self.recordFault(.accel, batch);
            return;
        };
        self.recordOk(.accel, now_ms);

        if (self.cfg.enable_stuck_detector) {
            const stuck = self.stuck_detectors[@backingInt(SensorId.accel)].observeAccelAxes(raw_s.x_mg, raw_s.y_mg, raw_s.z_mg, now_ms);
            if (stuck != .none) {
                batch.push(.{ .stuck_register_fault = .{ .sensor = .accel, .kind = stuck } });
            }
        }

        const cal_s = self.cal.accel.apply(raw_s);
        if (self.accel.orientation.update(cal_s, now_ms)) |orient| {
            batch.push(.{ .orientation_changed = .{
                .orientation = orient,
                .rotation_deg = orient.rotationDeg(),
            } });
        }

        const shock_ev = self.accel.shock.update(cal_s, now_ms);
        if (shock_ev != .none) {
            batch.push(.{ .drop_impact = shock_ev });
        }

        if (self.cfg.enable_motion_gestures) {
            const tap_ev = self.tap_detector.update(cal_s, now_ms);
            if (tap_ev != .none) batch.push(.{ .tap = tap_ev });
            if (self.tilt_detector.update(cal_s, now_ms)) |tilt_dir| {
                batch.push(.{ .tilt = tilt_dir });
            }
        }
    }
};

test "sensor_hub isolates dead ALS/accel I2C sensors so touch and cover events keep flowing" {
    var i2c_mock = mock.MockI2c{};
    const i2c = i2c_mock.interface();

    // Only TT21100 is present; OPT4001 (0x44) and LIS2DTW12 (0x18) will NACK!
    const tp_dev = i2c_mock.addDevice(tt21100.default_addr);
    tp_dev.stream_mode = true;

    var cover_pin = mock.MockGpio{ .level = .high }; // open
    var tp_pwr = mock.MockGpio{ .level = .low };
    var tp_xres = mock.MockGpio{ .level = .low };
    var tp_int = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{ .now_ms = 100 };

    var cover = try hall_cover.HallCover.init(cover_pin.interface(), clk.interface(), .{});
    _ = try cover.syncInitial();
    var tp = tt21100.Tt21100.init(i2c, clk.interface(), tt21100.default_addr, tp_pwr.interface(), tp_xres.interface(), tp_int.interface(), .{});
    try tp.powerOn();
    var als = als_mod.Opt4001.init(i2c, als_mod.default_addr, null);
    var acc = accel_mod.Lis2dtw12.init(i2c, clk.interface(), accel_mod.default_addr);

    var hub = SensorHub.init(&tp, &cover, &als, &acc, .{
        .touch = .{ .offset_x = 12, .offset_y = -8 },
    }, .{
        .als_interval_ms = 100,
        .accel_interval_ms = 20,
        .fault_threshold = 2,
    });

    // Inject calibrated touch tap while ALS & accel fail with NACK.
    var pkt: [64]u8 = @splat(0);
    const n1 = try tt21100.encodeReport(&.{.{ .id = 0, .x = 200, .y = 300, .pressure = 120, .major = 8, .minor = 8 }}, 1, &pkt);
    tp_dev.setStreamPacket(pkt[0..n1]);
    const b1 = hub.poll(clk.now_ms);
    var saw_touch = false;
    for (b1.slice()) |ev| {
        if (ev == .touch) {
            saw_touch = true;
            try std.testing.expectEqual(@as(u16, 212), ev.touch.primary_x);
            try std.testing.expectEqual(@as(u16, 292), ev.touch.primary_y);
        }
    }
    try std.testing.expect(saw_touch);
    try std.testing.expect(hub.isHealthy(.touch));

    // Second failing poll hits fault_threshold=2 on ALS & accel, emitting sensor_fault,
    // while touch release still emits .tap!
    clk.advance(120);
    const n2 = try tt21100.encodeReport(&.{}, 2, &pkt);
    tp_dev.setStreamPacket(pkt[0..n2]);
    const b2 = hub.poll(clk.now_ms);
    var saw_tap = false;
    var saw_als_fault = false;
    var saw_acc_fault = false;
    for (b2.slice()) |ev| {
        switch (ev) {
            .gesture => |g| if (g.kind == .tap) {
                saw_tap = true;
            },
            .sensor_fault => |f| {
                if (f.sensor == .als) saw_als_fault = true;
                if (f.sensor == .accel) saw_acc_fault = true;
            },
            else => {},
        }
    }
    try std.testing.expect(saw_tap);
    try std.testing.expect(saw_als_fault);
    try std.testing.expect(saw_acc_fault);
    try std.testing.expect(!hub.isHealthy(.als));
    try std.testing.expect(!hub.isHealthy(.accel));
    try std.testing.expect(hub.isHealthy(.touch));
    try std.testing.expect(hub.isHealthy(.hall_cover));
}

test "sensor_hub emits cover_sleep/wake, auto_frontlight_target, calibrated orientation, and drop_impact" {
    var i2c_mock = mock.MockI2c{};
    const i2c = i2c_mock.interface();

    const tp_dev = i2c_mock.addDevice(tt21100.default_addr);
    tp_dev.stream_mode = true;

    const als_dev = i2c_mock.addDevice(als_mod.default_addr);
    als_dev.word16_be_mode = true;
    const raw_als = als_mod.encodeRawResult(2, 1000, 0);
    als_dev.setReg16Be(als_mod.reg.result_h, raw_als.hi);
    als_dev.setReg16Be(als_mod.reg.result_l, raw_als.lo);

    const acc_dev = i2c_mock.addDevice(accel_mod.default_addr);
    // Physical sensor mounted rotated 90 deg: map_x = pos_y, map_y = neg_x.
    acc_dev.setReg16Le(accel_mod.reg.out_x_l + 0, accel_mod.encodeAxisRaw(0, .g4));
    acc_dev.setReg16Le(accel_mod.reg.out_x_l + 2, accel_mod.encodeAxisRaw(980, .g4));
    acc_dev.setReg16Le(accel_mod.reg.out_x_l + 4, accel_mod.encodeAxisRaw(80, .g4));

    var cover_pin = mock.MockGpio{ .level = .high };
    var tp_pwr = mock.MockGpio{ .level = .low };
    var tp_xres = mock.MockGpio{ .level = .low };
    var tp_int = mock.MockGpio{ .level = .high };
    var clk = mock.MockClock{ .now_ms = 200 };

    var cover = try hall_cover.HallCover.init(cover_pin.interface(), clk.interface(), .{});
    _ = try cover.syncInitial();
    var tp = tt21100.Tt21100.init(i2c, clk.interface(), tt21100.default_addr, tp_pwr.interface(), tp_xres.interface(), tp_int.interface(), .{});
    try tp.powerOn();
    var als = als_mod.Opt4001.init(i2c, als_mod.default_addr, null);
    var acc = accel_mod.Lis2dtw12.init(i2c, clk.interface(), accel_mod.default_addr);

    var hub = SensorHub.init(&tp, &cover, &als, &acc, .{
        .accel = .{ .map_x = .pos_y, .map_y = .neg_x, .map_z = .pos_z },
    }, .{ .als_interval_ms = 100, .accel_interval_ms = 20 });

    // First poll emits auto_frontlight_target and starts landscape_cw dwell.
    const b0 = hub.poll(clk.now_ms);
    var saw_fl = false;
    for (b0.slice()) |ev| {
        if (ev == .auto_frontlight_target) saw_fl = true;
    }
    try std.testing.expect(saw_fl);

    // After 400 ms hold -> orientation_changed to landscape_cw (90 deg).
    clk.advance(400);
    const b1 = hub.poll(clk.now_ms);
    var saw_orient = false;
    for (b1.slice()) |ev| {
        if (ev == .orientation_changed) {
            saw_orient = true;
            try std.testing.expectEqual(@as(u16, 90), ev.orientation_changed.rotation_deg);
        }
    }
    try std.testing.expect(saw_orient);

    // High-G shock -> emits drop_impact.
    acc_dev.setReg16Le(accel_mod.reg.out_x_l + 0, accel_mod.encodeAxisRaw(3800, .g4));
    clk.advance(30);
    const b2 = hub.poll(clk.now_ms);
    var saw_shock = false;
    for (b2.slice()) |ev| {
        if (ev == .drop_impact and ev.drop_impact == .shock_impact) saw_shock = true;
    }
    try std.testing.expect(saw_shock);

    // Close cover -> emits cover_sleep and powers off touch automatically.
    cover_pin.level = .low;
    _ = hub.poll(clk.now_ms);
    clk.advance(120);
    const b3 = hub.poll(clk.now_ms);
    var saw_sleep = false;
    for (b3.slice()) |ev| {
        if (ev == .cover_sleep) saw_sleep = true;
    }
    try std.testing.expect(saw_sleep);
    try std.testing.expect(!tp.powered);
    try std.testing.expectEqual(bus.GpioLevel.low, tp_pwr.level);
}
