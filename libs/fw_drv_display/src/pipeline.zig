//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified zero-heap `DisplayPipeline` integrating:
//! `blit.Surface` -> temperature-adjusted `lut.PanelLut` -> `dither` ->
//! `waveform_sched.WaveformScheduler` -> `tps651851` HV-ready gate & quiet-idle
//! auto-power-down -> `ed060khe.PanelTransport` + `tps61165` perceptual gamma
//! warm/cool frontlight smooth ramp.

const std = @import("std");
const bus = @import("bus.zig");
const mock_bus = @import("mock_bus.zig");
const tps651851 = @import("tps651851.zig");
const ed060khe = @import("ed060khe.zig");
const tps61165 = @import("tps61165.zig");
const lut = @import("lut.zig");
const dither = @import("dither.zig");
const waveform_sched = @import("waveform_sched.zig");
const blit = @import("blit.zig");

/// Policy controlling how `DisplayPipeline.flushFrame` handles `TPS651851` HV rails.
pub const HvPolicy = enum {
    /// Require caller to have powered up `TPS651851` beforehand; reject frames with `error.HvNotReady` if HV is off.
    require_hv_ready,
    /// Automatically power up HV rails before a flush and auto-power-down after `idle_powerdown_ms`.
    auto_manage,
};

/// Pipeline configuration.
pub const Config = struct {
    hv_policy: HvPolicy = .auto_manage,
    /// Quiet-idle timeout (ms) before `tick()` automatically powers down HV rails (`0` = immediate after flush).
    idle_powerdown_ms: u32 = 2_000,
    /// Border drive polarity during full `GC16`/`INIT` frames.
    border_white: bool = true,
    scheduler: waveform_sched.Config = .{},
};

/// Summary returned when `flushFrame` completes a panel update.
pub const FlushReport = struct {
    plan: waveform_sched.ScheduledRefresh,
    temp_c: i8,
    phases_driven: u8,
    lines_driven: u32,
};

/// Result of a periodic `DisplayPipeline.tick()` call.
pub const TickStatus = struct {
    frontlight_ramping: bool = false,
    hv_powered_down: bool = false,
    settle_pending: bool = false,
};

/// Errors produced by `DisplayPipeline`.
pub const Error = error{
    NotInitialized,
    HvNotReady,
    PmicFaultDuringRefresh,
    FrontlightUnavailable,
    RegionOutOfBounds,
} || tps651851.Error || ed060khe.LutError || ed060khe.TransportError ||
    tps61165.Error || dither.Error || waveform_sched.Error || blit.Error;

/// Unified display, dithering, anti-ghosting, HV PMIC, and frontlight controller.
pub const DisplayPipeline = struct {
    pmic: *tps651851.Driver,
    transport: ed060khe.PanelTransport,
    frontlight: ?*tps61165.Driver = null,
    lut_provider: ed060khe.LutProvider = ed060khe.defaultLutProvider(),
    clock: bus.Clock,
    calibration: lut.PanelCalibration = lut.PanelCalibration.defaultLinear(),
    config: Config = .{},

    scheduler: waveform_sched.WaveformScheduler = .{},
    active_lut: lut.PanelLut = undefined,
    initialized: bool = false,
    hv_active: bool = false,
    last_temp_c: i8 = 25,
    last_activity_ms: u64 = 0,
    frames_flushed: u32 = 0,
    hv_rejections: u32 = 0,
    auto_powerdowns: u32 = 0,

    /// Initialize pipeline state, configure scheduler, and resolve initial temperature-adjusted LUT.
    pub fn init(self: *DisplayPipeline) Error!void {
        self.scheduler = .{ .config = self.config.scheduler };
        const temp_c = try self.pmic.readTemperatureC();
        self.last_temp_c = temp_c;
        self.active_lut = self.calibration.resolveAtTemp(temp_c);
        self.hv_active = (self.pmic.state == .active);
        self.last_activity_ms = self.clock.nowMs();
        self.initialized = true;
    }

    /// Re-sample PMIC temperature and refresh `active_lut` if temperature changed.
    pub fn syncTemperatureLut(self: *DisplayPipeline) Error!i8 {
        if (!self.initialized) return error.NotInitialized;
        const temp_c = try self.pmic.readTemperatureC();
        if (temp_c != self.last_temp_c) {
            self.last_temp_c = temp_c;
            self.active_lut = self.calibration.resolveAtTemp(temp_c);
        }
        return temp_c;
    }

    /// Dither an 8-bit grayscale image through the temperature-adjusted `active_lut`,
    /// blit it into `dst_surface` at `(dst_x, dst_y)`, and register the dirty region with the scheduler.
    /// Caller supplies a temporary packed tile buffer (`tile_buf`) and optional `ErrorScratch` (zero heap).
    pub fn drawGray8AndMarkDirty(
        self: *DisplayPipeline,
        dst_surface: *blit.Surface,
        dst_x: u16,
        dst_y: u16,
        src_gray8: []const u8,
        src_stride: usize,
        w: u16,
        h: u16,
        algo: dither.Algorithm,
        depth: dither.OutputDepth,
        tile_buf: []u8,
        scratch: ?*dither.ErrorScratch,
        hint: waveform_sched.UpdateHint,
    ) Error!void {
        if (!self.initialized) return error.NotInitialized;
        const tile_stride = dither.packedStride(w);
        if (tile_buf.len < @as(usize, h) * tile_stride) return error.BufferTooSmall;
        if (@as(u32, dst_x) + w > ed060khe.width_px or @as(u32, dst_y) + h > ed060khe.height_px) {
            return error.RegionOutOfBounds;
        }

        try dither.ditherImage(
            algo,
            depth,
            &self.active_lut,
            src_gray8,
            src_stride,
            tile_buf,
            tile_stride,
            w,
            h,
            scratch,
        );
        dst_surface.blitGray4Masked(@intCast(dst_x), @intCast(dst_y), tile_buf, tile_stride, w, h, null);

        var stamped_hint = hint;
        if (stamped_hint.timestamp_ms == 0) stamped_hint.timestamp_ms = self.clock.nowMs();
        try self.scheduler.markDirty(.{ .x = dst_x, .y = dst_y, .width = w, .height = h }, stamped_hint);
    }

    /// Transfer accumulated dirty bounds from a `blit.Surface` into the waveform scheduler.
    pub fn submitSurfaceDirty(
        self: *DisplayPipeline,
        surface: *blit.Surface,
        hint: waveform_sched.UpdateHint,
    ) Error!bool {
        if (!self.initialized) return error.NotInitialized;
        const dirty_rect = surface.dirty.take() orelse return false;
        var stamped_hint = hint;
        if (stamped_hint.timestamp_ms == 0) stamped_hint.timestamp_ms = self.clock.nowMs();
        try self.scheduler.markDirty(dirty_rect.toPanelRect(), stamped_hint);
        return true;
    }

    /// Execute the next scheduled panel refresh (`TPS651851` HV gate -> `ED060KHE` scanlines).
    /// Returns `null` if no dirty region or pan-settle cleanup is due.
    pub fn flushFrame(
        self: *DisplayPipeline,
        prev_frame: ed060khe.FrameSource,
        next_frame: ed060khe.FrameSource,
    ) Error!?FlushReport {
        if (!self.initialized) return error.NotInitialized;

        const now = self.clock.nowMs();
        const temp_c = try self.syncTemperatureLut();
        const plan = (try self.scheduler.planNext(temp_c, now)) orelse return null;

        // Enforce HV-ready gate before allocating waveform scan or touching panel signals.
        switch (self.config.hv_policy) {
            .require_hv_ready => {
                const pg_ok = (self.pmic.state == .active) and (try self.pmic.isPowerGood());
                if (!pg_ok) {
                    self.hv_rejections += 1;
                    return error.HvNotReady;
                }
                self.hv_active = true;
            },
            .auto_manage => {
                if (self.pmic.state != .active) {
                    try self.pmic.powerUp();
                }
                self.hv_active = true;
            },
        }

        const lut_desc = try self.lut_provider.select(plan.mode, temp_c);
        errdefer self.emergencyHvOff();

        const rect = plan.rect.alignToSourceBus();
        const y_end: u16 = rect.y + rect.height;
        const x_end: u16 = rect.x + rect.width;
        const border_high = self.config.border_white and (plan.mode == .gc16 or plan.mode == .init);

        var prev_row: [ed060khe.packed_row_bytes]u8 = undefined;
        var next_row: [ed060khe.packed_row_bytes]u8 = undefined;
        var source_line: [ed060khe.source_clocks_per_line]u8 = undefined;
        var total_lines: u32 = 0;

        var phase: u8 = 0;
        while (phase < lut_desc.phase_count) : (phase += 1) {
            const faults = try self.pmic.checkFaults();
            if (faults.hasFatalFault() or !faults.pg.allHvGood()) {
                return error.PmicFaultDuringRefresh;
            }

            try self.transport.beginFrame(rect.y, y_end, border_high);
            var y: u16 = rect.y;
            while (y < y_end) : (y += 1) {
                prev_frame.readRow(y, &prev_row);
                next_frame.readRow(y, &next_row);
                @memset(&source_line, 0);

                var x: u16 = rect.x;
                while (x < x_end) : (x += ed060khe.pixels_per_source_byte) {
                    var packed_byte: u8 = 0;
                    var p: u16 = 0;
                    while (p < ed060khe.pixels_per_source_byte) : (p += 1) {
                        const px = x + p;
                        const code: u2 = @backingInt(lut_desc.phaseCode(
                            ed060khe.getPackedPixel(&prev_row, px),
                            ed060khe.getPackedPixel(&next_row, px),
                            phase,
                        ));
                        const shift: u3 = @intCast((3 - p) * 2);
                        packed_byte |= @as(u8, code) << shift;
                    }
                    source_line[x / ed060khe.pixels_per_source_byte] = packed_byte;
                }

                try self.transport.writeSourceLine(y, &source_line);
                total_lines += 1;
            }
            try self.transport.endFrame();
        }

        self.scheduler.commitRefresh(plan);
        self.frames_flushed += 1;
        self.last_activity_ms = self.clock.nowMs();

        if (self.config.hv_policy == .auto_manage and self.config.idle_powerdown_ms == 0) {
            try self.powerDownHv();
        }

        return .{
            .plan = plan,
            .temp_c = temp_c,
            .phases_driven = lut_desc.phase_count,
            .lines_driven = total_lines,
        };
    }

    /// Periodic maintenance: advance perceptual warm/cool frontlight soft ramp and
    /// automatically power down HV rails after `idle_powerdown_ms` of quiet idle.
    pub fn tick(self: *DisplayPipeline) Error!TickStatus {
        if (!self.initialized) return error.NotInitialized;
        var st = TickStatus{};

        if (self.frontlight) |fl| {
            st.frontlight_ramping = try fl.tick();
        }

        const now = self.clock.nowMs();
        if (self.hv_active and self.pmic.state == .active and
            (now - self.last_activity_ms) >= self.config.idle_powerdown_ms)
        {
            try self.powerDownHv();
            self.auto_powerdowns += 1;
            st.hv_powered_down = true;
        }

        if (self.scheduler.planNext(self.last_temp_c, now) catch null) |_| {
            st.settle_pending = true;
        }
        return st;
    }

    /// Start a smooth perceptual gamma warm/cool frontlight ramp via `TPS61165`.
    pub fn rampFrontlight(self: *DisplayPipeline, brightness_permille: u16, warmth_permille: u16, duration_ms: u32) Error!void {
        const fl = self.frontlight orelse return error.FrontlightUnavailable;
        try fl.rampTo(brightness_permille, warmth_permille, duration_ms);
    }

    /// Immediately apply frontlight brightness & warmth.
    pub fn setFrontlightImmediate(self: *DisplayPipeline, brightness_permille: u16, warmth_permille: u16) Error!tps61165.ChannelDuties {
        const fl = self.frontlight orelse return error.FrontlightUnavailable;
        return fl.setImmediate(brightness_permille, warmth_permille);
    }

    /// Safely power down HV rails and park panel logic signals low.
    pub fn powerDownHv(self: *DisplayPipeline) Error!void {
        self.transport.setIdleSignals();
        if (self.pmic.state == .active) {
            try self.pmic.powerDown();
        }
        self.hv_active = false;
    }

    /// Best-effort non-failing emergency HV shutdown.
    pub fn emergencyHvOff(self: *DisplayPipeline) void {
        self.transport.setIdleSignals();
        self.pmic.emergencyShutdown();
        self.hv_active = false;
    }
};

const PipeMockTransport = struct {
    frames: u32 = 0,
    lines: u32 = 0,
    idle_calls: u32 = 0,

    fn interface(self: *PipeMockTransport) ed060khe.PanelTransport {
        return .{
            .ptr = self,
            .vtable = &.{
                .beginFrame = beginImpl,
                .writeSourceLine = lineImpl,
                .endFrame = endImpl,
                .setIdleSignals = idleImpl,
            },
        };
    }

    fn beginImpl(ctx: *anyopaque, _: u16, _: u16, _: bool) ed060khe.TransportError!void {
        const self: *PipeMockTransport = @ptrCast(@alignCast(ctx));
        self.frames += 1;
    }
    fn lineImpl(ctx: *anyopaque, _: u16, _: []const u8) ed060khe.TransportError!void {
        const self: *PipeMockTransport = @ptrCast(@alignCast(ctx));
        self.lines += 1;
    }
    fn endImpl(_: *anyopaque) ed060khe.TransportError!void {}
    fn idleImpl(ctx: *anyopaque) void {
        const self: *PipeMockTransport = @ptrCast(@alignCast(ctx));
        self.idle_calls += 1;
    }
};

const PipeFixture = struct {
    clk: mock_bus.MockClock = .{},
    i2c: mock_bus.MockI2c = .{},
    wakeup: mock_bus.MockGpio = .{ .id = 1 },
    pwrup: mock_bus.MockGpio = .{ .id = 2 },
    vcom_ctrl: mock_bus.MockGpio = .{ .id = 3 },
    pwrgood: mock_bus.MockGpio = .{ .id = 4, .state = true },
    cool_pwm: mock_bus.MockPwm = .{ .id = 1 },
    warm_pwm: mock_bus.MockPwm = .{ .id = 2 },
    pmic: tps651851.Driver = undefined,
    fl: tps61165.Driver = undefined,
    transport: PipeMockTransport = .{},

    fn init(self: *PipeFixture, temp_c: i8) !*mock_bus.I2cDevice {
        const dev = self.i2c.addDevice(tps651851.default_addr);
        dev.regs[@backingInt(tps651851.Reg.revid)] = 0x65;
        dev.regs[@backingInt(tps651851.Reg.tmst_value)] = @bitCast(temp_c);
        dev.read_clear_mask[@backingInt(tps651851.Reg.int1)] = 0xFF;
        dev.read_clear_mask[@backingInt(tps651851.Reg.int2)] = 0xFF;
        dev.on_write = onPmicWrite;

        self.pmic = .{
            .i2c = self.i2c.interface(),
            .wakeup = self.wakeup.interface(),
            .pwrup = self.pwrup.interface(),
            .vcom_ctrl = self.vcom_ctrl.interface(),
            .pwrgood = self.pwrgood.interface(),
            .clock = self.clk.interface(),
        };
        try self.pmic.init();
        _ = try self.pmic.setVcomMv(1700);

        self.fl = .{
            .cool_pwm = self.cool_pwm.interface(),
            .warm_pwm = self.warm_pwm.interface(),
            .clock = self.clk.interface(),
        };
        try self.fl.init();
        return dev;
    }

    fn onPmicWrite(dev: *mock_bus.I2cDevice, reg: u8, val: u8) void {
        if (reg == @backingInt(tps651851.Reg.enable)) {
            dev.regs[@backingInt(tps651851.Reg.pg)] = if ((val & tps651851.enable_bits.active) != 0)
                tps651851.PgStatus.hv_mask
            else
                0x00;
        } else if (reg == @backingInt(tps651851.Reg.tmst1) and (val & tps651851.tmst1_bits.read_therm) != 0) {
            dev.regs[@backingInt(tps651851.Reg.tmst1)] = tps651851.tmst1_bits.conv_end;
        }
    }
};

test "pipeline rejects frames when HV is off under require_hv_ready policy" {
    var fx = PipeFixture{};
    _ = try fx.init(24);

    var pipe = DisplayPipeline{
        .pmic = &fx.pmic,
        .transport = fx.transport.interface(),
        .frontlight = &fx.fl,
        .clock = fx.clk.interface(),
        .config = .{ .hv_policy = .require_hv_ready, .idle_powerdown_ms = 1000 },
    };
    try pipe.init();

    // Mark dirty rect while HV PMIC is still in sleep -> must reject with HvNotReady and 0 transport frames.
    try pipe.scheduler.markDirty(.{ .x = 0, .y = 0, .width = 16, .height = 8 }, .{ .preferred_mode = .du });
    const white = ed060khe.SolidFrame{ .gray4 = 15 };
    const black = ed060khe.SolidFrame{ .gray4 = 0 };

    try std.testing.expectError(error.HvNotReady, pipe.flushFrame(white.source(), black.source()));
    try std.testing.expectEqual(@as(u32, 1), pipe.hv_rejections);
    try std.testing.expectEqual(@as(u32, 0), fx.transport.frames);

    // Once HV is powered up and Power-Good, the exact same queued frame flushes cleanly.
    try fx.pmic.powerUp();
    const rep = (try pipe.flushFrame(white.source(), black.source())).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.du, rep.plan.mode);
    try std.testing.expect(fx.transport.frames > 0);
}

test "pipeline runs blit->lut->dither->sched->HV auto power-down and frontlight ramp end-to-end" {
    var fx = PipeFixture{};
    const dev = try fx.init(20);

    const cal = try lut.PanelCalibration.fromParams(0x1300, .{
        .gamma_permille = 1800,
        .contrast_permille = 1100,
        .black_point = 6,
        .white_point = 249,
        .temp_contrast_slope_per_10c = -15,
    });
    var pipe = DisplayPipeline{
        .pmic = &fx.pmic,
        .transport = fx.transport.interface(),
        .frontlight = &fx.fl,
        .clock = fx.clk.interface(),
        .calibration = cal,
        .config = .{ .hv_policy = .auto_manage, .idle_powerdown_ms = 500 },
    };
    try pipe.init();

    // Draw an 8-bit grayscale gradient via LUT + dither into a small surface and schedule dirty rect.
    const surf_stride = comptime blit.packedStride(32);
    var surf_buf: [16 * surf_stride]u8 = @splat(0xFF);
    var surf = try blit.Surface.init(&surf_buf, 32, 16);
    var gray8: [16 * 16]u8 = undefined;
    for (0..16) |y| {
        for (0..16) |x| gray8[y * 16 + x] = @intCast((x * 16) + y);
    }
    const tile_stride = comptime dither.packedStride(16);
    var tile_buf: [16 * tile_stride]u8 = undefined;
    var scratch = dither.ErrorScratch{};

    try pipe.drawGray8AndMarkDirty(
        &surf,
        4,
        0,
        &gray8,
        16,
        16,
        16,
        .floyd_steinberg_serpentine,
        .gray4_16,
        &tile_buf,
        &scratch,
        .{ .preferred_mode = .gc16 },
    );
    try std.testing.expect(surf.dirty.rect != null);

    // Start perceptual gamma warm/cool frontlight smooth ramp (0 -> 800 brightness, 700 warm over 400 ms).
    try pipe.rampFrontlight(800, 700, 400);

    // Change die temperature to +5 C before flush -> pipeline re-interpolates LUT automatically.
    dev.regs[@backingInt(tps651851.Reg.tmst_value)] = 5;
    const white = ed060khe.SolidFrame{ .gray4 = 15 };
    const black = ed060khe.SolidFrame{ .gray4 = 0 };
    const rep = (try pipe.flushFrame(white.source(), black.source())).?;
    try std.testing.expectEqual(@as(i8, 5), rep.temp_c);
    try std.testing.expectEqual(@as(i8, 5), pipe.active_lut.temp_c);
    try std.testing.expect(pipe.hv_active);
    try std.testing.expectEqual(tps651851.PowerState.active, fx.pmic.state);

    // At +200 ms: frontlight mid-ramp (warm > cool), HV still warm (< 500 ms idle timeout).
    fx.clk.advance(200);
    const t1 = try pipe.tick();
    try std.testing.expect(t1.frontlight_ramping);
    try std.testing.expect(!t1.hv_powered_down);
    try std.testing.expect(fx.warm_pwm.duty_bps > fx.cool_pwm.duty_bps);
    try std.testing.expect(pipe.hv_active);

    // At +400 ms total: frontlight reaches target and stops ramping, HV still warm.
    fx.clk.advance(200);
    const t2 = try pipe.tick();
    try std.testing.expect(!t2.frontlight_ramping);
    try std.testing.expect(!t2.hv_powered_down);

    // At +500 ms since last activity: quiet-idle HV auto-power-down fires cleanly!
    fx.clk.advance(100);
    const t3 = try pipe.tick();
    try std.testing.expect(t3.hv_powered_down);
    try std.testing.expect(!pipe.hv_active);
    try std.testing.expectEqual(tps651851.PowerState.sleep, fx.pmic.state);
    try std.testing.expectEqual(@as(u32, 1), pipe.auto_powerdowns);
}

test "pipeline submitSurfaceDirty and mid-refresh PMIC fault triggers emergency HV shutdown" {
    var fx = PipeFixture{};
    const dev = try fx.init(24);

    var pipe = DisplayPipeline{
        .pmic = &fx.pmic,
        .transport = fx.transport.interface(),
        .frontlight = null,
        .clock = fx.clk.interface(),
        .config = .{ .hv_policy = .require_hv_ready, .idle_powerdown_ms = 1000 },
    };
    try pipe.init();
    try std.testing.expectError(error.FrontlightUnavailable, pipe.rampFrontlight(500, 500, 100));

    const s_stride = comptime blit.packedStride(32);
    var buf: [16 * s_stride]u8 = @splat(0xFF);
    var surf = try blit.Surface.init(&buf, 32, 16);
    try std.testing.expect(!try pipe.submitSurfaceDirty(&surf, .{}));

    surf.fillRoundedRect(.{ .x = 4, .y = 2, .w = 16, .h = 10 }, 3, 2);
    try std.testing.expect(try pipe.submitSurfaceDirty(&surf, .{ .preferred_mode = .du }));

    // Power up PMIC, then drop PG register while keeping PWRGOOD pin high to simulate mid-frame fault.
    try fx.pmic.powerUp();
    dev.regs[@backingInt(tps651851.Reg.pg)] = tps651851.PgStatus.hv_mask;
    // Inject undervoltage flag into INT2 before phase 0 fault check.
    dev.regs[@backingInt(tps651851.Reg.int2)] = tps651851.FaultStatus.int2_vddh_uv;

    const white = ed060khe.SolidFrame{ .gray4 = 15 };
    const black = ed060khe.SolidFrame{ .gray4 = 0 };
    try std.testing.expectError(error.PmicFaultDuringRefresh, pipe.flushFrame(white.source(), black.source()));
    try std.testing.expect(!pipe.hv_active);
    try std.testing.expect(!fx.vcom_ctrl.state);
    try std.testing.expect(!fx.pwrup.state);
}
