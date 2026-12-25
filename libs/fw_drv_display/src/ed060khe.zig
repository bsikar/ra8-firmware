//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! E Ink Carta 1300 `ED060KHE` (`1072×1448`, 16-gray, 8-bit parallel direct
//! drive) panel driver and refresh controller.
//!
//! Features:
//! - Full `GC16` / `INIT`, Carta 1300 `GLR16`, and fast `DU` / `A2` modes
//! - Partial region update with 4-pixel source-bus alignment and dirty-row windowing
//! - Weighted ghosting counter with optional automatic `GC16` de-ghosting upgrade
//! - Pluggable temperature-indexed waveform LUT provider (with built-in fallback)
//! - Safe HV PMIC power-down guaranteed on refresh error and idle timeout

const std = @import("std");
const bus = @import("bus.zig");
const mock_bus = @import("mock_bus.zig");
const tps651851 = @import("tps651851.zig");

/// Native ED060KHE panel horizontal resolution in pixels.
pub const width_px: u16 = 1072;
/// Native ED060KHE panel vertical resolution in pixels.
pub const height_px: u16 = 1448;
/// Native grayscale levels (4 bits per pixel: `0 = black`, `15 = white`).
pub const grayscale_levels: u8 = 16;
/// Pixels carried per 8-bit parallel source clock (`4 × 2-bit` phase codes).
pub const pixels_per_source_byte: u16 = 4;
/// Source driver clock bytes per scanline (`1072 / 4 = 268`).
pub const source_clocks_per_line: usize = width_px / pixels_per_source_byte;
/// Packed 4-bpp framebuffer row stride in bytes (`1072 / 2 = 536`).
pub const packed_row_bytes: usize = width_px / 2;

/// Absolute panel operating temperature limits in °C (waveform guard).
pub const abs_min_temp_c: i8 = -10;
pub const abs_max_temp_c: i8 = 60;

/// 2-bit EPD source phase drive code.
pub const PhaseDrive = enum(u2) {
    nop = 0b00,
    black = 0b01,
    white = 0b10,
    nop_alt = 0b11,
};

/// Waveform refresh modes supported on ED060KHE Carta 1300.
pub const RefreshMode = enum {
    /// Full de-ghosting reset cycle (black/white clear).
    init,
    /// Full 16-level grayscale refresh (clears ghosting).
    gc16,
    /// Carta 1300 FastGLR 16-level reduced-flash grayscale.
    glr16,
    /// Fast 2-level direct update (text/UI).
    du,
    /// Ultra-fast 2-level animation/panning update.
    a2,
};

/// Panel update rectangle in pixel coordinates.
pub const Rect = struct {
    x: u16,
    y: u16,
    width: u16,
    height: u16,

    pub fn full() Rect {
        return .{ .x = 0, .y = 0, .width = width_px, .height = height_px };
    }

    pub fn isValid(self: Rect) bool {
        if (self.width == 0 or self.height == 0) return false;
        const x_end: u32 = @as(u32, self.x) + @as(u32, self.width);
        const y_end: u32 = @as(u32, self.y) + @as(u32, self.height);
        return x_end <= width_px and y_end <= height_px;
    }

    /// Expand horizontally to the enclosing 4-pixel source-bus boundary.
    pub fn alignToSourceBus(self: Rect) Rect {
        const aligned_x: u16 = self.x & ~@as(u16, 3);
        const raw_end: u32 = @as(u32, self.x) + @as(u32, self.width);
        const aligned_end: u32 = @min(@as(u32, width_px), (raw_end + 3) & ~@as(u32, 3));
        return .{
            .x = aligned_x,
            .y = self.y,
            .width = @intCast(aligned_end - aligned_x),
            .height = self.height,
        };
    }
};

/// Waveform LUT errors.
pub const LutError = error{
    TemperatureOutOfRange,
    UnsupportedMode,
};

/// Descriptor returned by a `LutProvider` for a `(mode, temp_c)` query.
pub const LutDescriptor = struct {
    mode: RefreshMode,
    temp_band: u8,
    phase_count: u8,
    frame_period_us: u32,
    ctx: ?*const anyopaque = null,
    phase_fn: *const fn (ctx: ?*const anyopaque, prev_gray: u4, next_gray: u4, phase: u8) PhaseDrive,

    pub fn phaseCode(self: LutDescriptor, prev_gray: u4, next_gray: u4, phase: u8) PhaseDrive {
        return self.phase_fn(self.ctx, prev_gray, next_gray, phase);
    }
};

/// Pluggable temperature-indexed waveform LUT provider (Tier 1/2/3 `.wbf` hook).
pub const LutProvider = struct {
    ptr: ?*const anyopaque = null,
    selectFn: *const fn (ctx: ?*const anyopaque, mode: RefreshMode, temp_c: i8) LutError!LutDescriptor,

    pub fn select(self: LutProvider, mode: RefreshMode, temp_c: i8) LutError!LutDescriptor {
        return self.selectFn(self.ptr, mode, temp_c);
    }
};

/// Map panel temperature (°C) to one of 6 standard E-Ink thermal bands.
pub fn temperatureBand(temp_c: i8) LutError!u8 {
    if (temp_c < abs_min_temp_c or temp_c > abs_max_temp_c) return error.TemperatureOutOfRange;
    if (temp_c < 0) return 0;
    if (temp_c < 10) return 1;
    if (temp_c < 20) return 2;
    if (temp_c < 30) return 3;
    if (temp_c < 40) return 4;
    return 5;
}

/// Built-in deterministic Tier-1 bring-up waveform LUT provider.
pub fn defaultLutProvider() LutProvider {
    return .{
        .ptr = null,
        .selectFn = defaultSelectLut,
    };
}

fn defaultSelectLut(_: ?*const anyopaque, mode: RefreshMode, temp_c: i8) LutError!LutDescriptor {
    const band = try temperatureBand(temp_c);
    // Colder temperatures require more drive phases for full ink particle travel.
    const cold_extra: u8 = switch (band) {
        0 => 4,
        1 => 2,
        2 => 1,
        else => 0,
    };
    const base_phases: u8 = switch (mode) {
        .init => 12,
        .gc16 => 10,
        .glr16 => 8,
        .du => 4,
        .a2 => 2,
    };
    const phase_fn: *const fn (?*const anyopaque, u4, u4, u8) PhaseDrive = switch (mode) {
        .init => phaseInit,
        .gc16, .glr16 => phaseGray16,
        .du, .a2 => phaseBinary,
    };
    return .{
        .mode = mode,
        .temp_band = band,
        .phase_count = base_phases + cold_extra,
        .frame_period_us = 11_765, // ~85 Hz frame scan
        .phase_fn = phase_fn,
    };
}

fn phaseInit(_: ?*const anyopaque, _: u4, next_gray: u4, phase: u8) PhaseDrive {
    if (phase < 4) return .black;
    if (phase < 8) return .white;
    return if (next_gray >= 8) .white else .black;
}

fn phaseGray16(_: ?*const anyopaque, prev_gray: u4, next_gray: u4, phase: u8) PhaseDrive {
    if (prev_gray == next_gray) return .nop;
    if (next_gray > prev_gray) {
        const delta: u8 = @as(u8, next_gray - prev_gray);
        return if (phase < delta) .white else .nop;
    } else {
        const delta: u8 = @as(u8, prev_gray - next_gray);
        return if (phase < delta) .black else .nop;
    }
}

fn phaseBinary(_: ?*const anyopaque, prev_gray: u4, next_gray: u4, _: u8) PhaseDrive {
    const prev_hi = prev_gray >= 8;
    const next_hi = next_gray >= 8;
    if (prev_hi == next_hi) return .nop;
    return if (next_hi) .white else .black;
}

/// Errors returned by low-level parallel EPD panel transport (`GLCDC` or `DMAC->PORT9`).
pub const TransportError = error{
    TransferFailed,
    TimingFault,
    BusDisabled,
};

/// Abstract parallel EPD scanline transport (binds to GLCDC or DMAC->PORT9.PCNTR3).
pub const PanelTransport = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        beginFrame: *const fn (ctx: *anyopaque, y_start: u16, y_end: u16, border_high: bool) TransportError!void,
        writeSourceLine: *const fn (ctx: *anyopaque, y: u16, source_bytes: []const u8) TransportError!void,
        endFrame: *const fn (ctx: *anyopaque) TransportError!void,
        setIdleSignals: *const fn (ctx: *anyopaque) void,
    };

    pub fn beginFrame(self: PanelTransport, y_start: u16, y_end: u16, border_high: bool) TransportError!void {
        return self.vtable.beginFrame(self.ptr, y_start, y_end, border_high);
    }

    pub fn writeSourceLine(self: PanelTransport, y: u16, source_bytes: []const u8) TransportError!void {
        return self.vtable.writeSourceLine(self.ptr, y, source_bytes);
    }

    pub fn endFrame(self: PanelTransport) TransportError!void {
        return self.vtable.endFrame(self.ptr);
    }

    pub fn setIdleSignals(self: PanelTransport) void {
        self.vtable.setIdleSignals(self.ptr);
    }
};

/// Row-streaming 4-bpp grayscale frame source (zero large heap/stack buffers).
pub const FrameSource = struct {
    ptr: *const anyopaque,
    readRowFn: *const fn (ctx: *const anyopaque, y: u16, out_row: *[packed_row_bytes]u8) void,

    pub fn readRow(self: FrameSource, y: u16, out_row: *[packed_row_bytes]u8) void {
        self.readRowFn(self.ptr, y, out_row);
    }
};

/// Constant-color 4-bpp `FrameSource` helper (useful for clears and tests).
pub const SolidFrame = struct {
    gray4: u4,

    pub fn source(self: *const SolidFrame) FrameSource {
        return .{ .ptr = self, .readRowFn = readRowImpl };
    }

    fn readRowImpl(ctx: *const anyopaque, _: u16, out_row: *[packed_row_bytes]u8) void {
        const self: *const SolidFrame = @ptrCast(@alignCast(ctx));
        const byte: u8 = (@as(u8, self.gray4) << 4) | @as(u8, self.gray4);
        @memset(out_row, byte);
    }
};

/// Read a 4-bit pixel (`0..15`) from a packed `packed_row_bytes` scanline.
pub fn getPackedPixel(row: *const [packed_row_bytes]u8, x: u16) u4 {
    const byte = row[x >> 1];
    return if ((x & 1) == 0) @truncate(byte >> 4) else @truncate(byte & 0x0F);
}

/// Write a 4-bit pixel (`0..15`) into a packed `packed_row_bytes` scanline.
pub fn setPackedPixel(row: *[packed_row_bytes]u8, x: u16, gray4: u4) void {
    const idx = x >> 1;
    if ((x & 1) == 0) {
        row[idx] = (row[idx] & 0x0F) | (@as(u8, gray4) << 4);
    } else {
        row[idx] = (row[idx] & 0xF0) | @as(u8, gray4);
    }
}

/// Controller configuration.
pub const Config = struct {
    /// Ghosting score threshold at which `auto_gc16` upgrades fast modes to `gc16`.
    gc16_ghosting_threshold: u16 = 6,
    /// Automatically promote `du`/`a2` to `gc16` when `ghosting_score >= threshold`.
    auto_gc16: bool = true,
    du_ghosting_weight: u8 = 1,
    a2_ghosting_weight: u8 = 2,
    /// Delay before `pollIdle()` powers down HV rails; `0` powers down immediately after refresh.
    idle_powerdown_ms: u32 = 0,
    /// Border drive polarity during full refresh (`true` = white border).
    border_white: bool = true,
};

/// Result summary of a completed panel refresh.
pub const RefreshStats = struct {
    requested_mode: RefreshMode,
    effective_mode: RefreshMode,
    aligned_rect: Rect,
    temp_c: i8,
    temp_band: u8,
    phases_driven: u8,
    lines_driven: u32,
};

/// Errors returned by `ed060khe.Controller`.
pub const Error = error{
    InvalidRect,
    PmicFaultDuringRefresh,
} || tps651851.Error || LutError || TransportError;

/// E Ink Carta 1300 `ED060KHE` panel refresh controller.
pub const Controller = struct {
    pmic: *tps651851.Driver,
    transport: PanelTransport,
    lut_provider: LutProvider = defaultLutProvider(),
    clock: bus.Clock,
    config: Config = .{},

    ghosting_score: u16 = 0,
    partial_refresh_count: u32 = 0,
    total_refresh_count: u32 = 0,
    last_temp_c: i8 = 25,
    last_activity_ms: u64 = 0,
    hv_powered: bool = false,

    /// Report whether accumulated ghosting has reached the `GC16` de-ghosting threshold.
    pub fn needsFullRefresh(self: *const Controller) bool {
        return self.ghosting_score >= self.config.gc16_ghosting_threshold;
    }

    /// Execute a full-panel refresh (`1072×1448`).
    pub fn refreshFull(
        self: *Controller,
        mode: RefreshMode,
        prev_frame: FrameSource,
        next_frame: FrameSource,
    ) Error!RefreshStats {
        return self.refreshRegion(Rect.full(), mode, prev_frame, next_frame);
    }

    /// Execute a full or partial region refresh with automatic PMIC sequencing,
    /// temperature-indexed LUT selection, fault checking, and safe HV power-down.
    pub fn refreshRegion(
        self: *Controller,
        rect: Rect,
        requested_mode: RefreshMode,
        prev_frame: FrameSource,
        next_frame: FrameSource,
    ) Error!RefreshStats {
        if (!rect.isValid()) return error.InvalidRect;
        const aligned = rect.alignToSourceBus();

        const effective_mode: RefreshMode = if (self.config.auto_gc16 and
            (requested_mode == .du or requested_mode == .a2) and
            self.needsFullRefresh())
            .gc16
        else
            requested_mode;

        const temp_c = try self.pmic.readTemperatureC();
        self.last_temp_c = temp_c;
        const lut = try self.lut_provider.select(effective_mode, temp_c);

        // Guarantee safe HV power-down on any error mid-refresh.
        errdefer self.emergencyPowerDown();

        if (!self.hv_powered) {
            try self.pmic.powerUp();
            self.hv_powered = true;
        }

        const y_end: u16 = aligned.y + aligned.height;
        const x_end: u16 = aligned.x + aligned.width;
        const border_high = self.config.border_white and (effective_mode == .gc16 or effective_mode == .init);

        var prev_row: [packed_row_bytes]u8 = undefined;
        var next_row: [packed_row_bytes]u8 = undefined;
        var source_line: [source_clocks_per_line]u8 = undefined;
        var total_lines: u32 = 0;

        var phase: u8 = 0;
        while (phase < lut.phase_count) : (phase += 1) {
            const faults = try self.pmic.checkFaults();
            if (faults.hasFatalFault() or !faults.pg.allHvGood()) {
                return error.PmicFaultDuringRefresh;
            }

            try self.transport.beginFrame(aligned.y, y_end, border_high);

            var y: u16 = aligned.y;
            while (y < y_end) : (y += 1) {
                prev_frame.readRow(y, &prev_row);
                next_frame.readRow(y, &next_row);
                @memset(&source_line, 0);

                var x: u16 = aligned.x;
                while (x < x_end) : (x += pixels_per_source_byte) {
                    var packed_byte: u8 = 0;
                    var p: u16 = 0;
                    while (p < pixels_per_source_byte) : (p += 1) {
                        const px = x + p;
                        const code: u2 = if (px >= rect.x and px < rect.x + rect.width)
                            @backingInt(lut.phaseCode(
                                getPackedPixel(&prev_row, px),
                                getPackedPixel(&next_row, px),
                                phase,
                            ))
                        else
                            0;
                        const shift: u3 = @intCast((3 - p) * 2);
                        packed_byte |= @as(u8, code) << shift;
                    }
                    source_line[x / pixels_per_source_byte] = packed_byte;
                }

                try self.transport.writeSourceLine(y, &source_line);
                total_lines += 1;
            }

            try self.transport.endFrame();
        }

        // Update ghosting state after successful waveform completion.
        switch (effective_mode) {
            .init, .gc16 => {
                self.ghosting_score = 0;
                self.partial_refresh_count = 0;
            },
            .glr16 => {
                self.partial_refresh_count += 1;
            },
            .du => {
                self.ghosting_score +|= self.config.du_ghosting_weight;
                self.partial_refresh_count += 1;
            },
            .a2 => {
                self.ghosting_score +|= self.config.a2_ghosting_weight;
                self.partial_refresh_count += 1;
            },
        }
        self.total_refresh_count += 1;
        self.last_activity_ms = self.clock.nowMs();

        if (self.config.idle_powerdown_ms == 0) {
            try self.safePowerDown();
        }

        return .{
            .requested_mode = requested_mode,
            .effective_mode = effective_mode,
            .aligned_rect = aligned,
            .temp_c = temp_c,
            .temp_band = lut.temp_band,
            .phases_driven = lut.phase_count,
            .lines_driven = total_lines,
        };
    }

    /// Power down HV rails if idle period has elapsed since last refresh.
    pub fn pollIdle(self: *Controller) Error!bool {
        if (!self.hv_powered) return false;
        if (self.clock.nowMs() - self.last_activity_ms >= self.config.idle_powerdown_ms) {
            try self.safePowerDown();
            return true;
        }
        return false;
    }

    /// Drive panel logic signals low/safe and execute strict PMIC HV power-down.
    pub fn safePowerDown(self: *Controller) Error!void {
        self.transport.setIdleSignals();
        if (self.hv_powered) {
            try self.pmic.powerDown();
            self.hv_powered = false;
        }
    }

    /// Best-effort non-failing HV shutdown used on mid-refresh errors.
    pub fn emergencyPowerDown(self: *Controller) void {
        self.transport.setIdleSignals();
        self.pmic.emergencyShutdown();
        self.hv_powered = false;
    }
};

const MockPanelTransport = struct {
    frames_begun: u32 = 0,
    frames_ended: u32 = 0,
    lines_written: u32 = 0,
    idle_calls: u32 = 0,
    last_y_start: u16 = 0,
    last_y_end: u16 = 0,
    non_zero_source_bytes: u32 = 0,
    fail_on_line: ?u32 = null,

    fn interface(self: *MockPanelTransport) PanelTransport {
        return .{
            .ptr = self,
            .vtable = &.{
                .beginFrame = beginFrameImpl,
                .writeSourceLine = writeLineImpl,
                .endFrame = endFrameImpl,
                .setIdleSignals = idleImpl,
            },
        };
    }

    fn beginFrameImpl(ctx: *anyopaque, y_start: u16, y_end: u16, _: bool) TransportError!void {
        const self: *MockPanelTransport = @ptrCast(@alignCast(ctx));
        self.frames_begun += 1;
        self.last_y_start = y_start;
        self.last_y_end = y_end;
    }

    fn writeLineImpl(ctx: *anyopaque, _: u16, source_bytes: []const u8) TransportError!void {
        const self: *MockPanelTransport = @ptrCast(@alignCast(ctx));
        if (self.fail_on_line) |n| {
            if (self.lines_written == n) return error.TransferFailed;
        }
        self.lines_written += 1;
        for (source_bytes) |b| {
            if (b != 0) self.non_zero_source_bytes += 1;
        }
    }

    fn endFrameImpl(ctx: *anyopaque) TransportError!void {
        const self: *MockPanelTransport = @ptrCast(@alignCast(ctx));
        self.frames_ended += 1;
    }

    fn idleImpl(ctx: *anyopaque) void {
        const self: *MockPanelTransport = @ptrCast(@alignCast(ctx));
        self.idle_calls += 1;
    }
};

const PanelTestFixture = struct {
    clk: mock_bus.MockClock = .{},
    i2c: mock_bus.MockI2c = .{},
    wakeup: mock_bus.MockGpio = .{ .id = 1 },
    pwrup: mock_bus.MockGpio = .{ .id = 2 },
    vcom_ctrl: mock_bus.MockGpio = .{ .id = 3 },
    pwrgood: mock_bus.MockGpio = .{ .id = 4, .state = true },
    pmic: tps651851.Driver = undefined,
    transport: MockPanelTransport = .{},

    fn init(self: *PanelTestFixture, temp_c: i8) !*mock_bus.I2cDevice {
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
        _ = try self.pmic.setVcomMv(1750);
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

test "ed060khe partial refresh aligns rect, tracks ghosting, and auto-upgrades to GC16" {
    var fx = PanelTestFixture{};
    _ = try fx.init(24);

    var ctrl = Controller{
        .pmic = &fx.pmic,
        .transport = fx.transport.interface(),
        .clock = fx.clk.interface(),
        .config = .{
            .gc16_ghosting_threshold = 4,
            .auto_gc16 = true,
            .du_ghosting_weight = 1,
            .a2_ghosting_weight = 2,
            .idle_powerdown_ms = 0,
        },
    };

    const white = SolidFrame{ .gray4 = 15 };
    const black = SolidFrame{ .gray4 = 0 };

    // Invalid rects must be rejected before touching HV PMIC.
    try std.testing.expectError(error.InvalidRect, ctrl.refreshRegion(.{ .x = 0, .y = 0, .width = 0, .height = 10 }, .du, white.source(), black.source()));
    try std.testing.expectError(error.InvalidRect, ctrl.refreshRegion(.{ .x = 1070, .y = 0, .width = 8, .height = 10 }, .du, white.source(), black.source()));

    // Unaligned partial rect x=5, w=10 -> aligned x=4, w=12.
    const r = Rect{ .x = 5, .y = 100, .width = 10, .height = 4 };
    const s1 = try ctrl.refreshRegion(r, .a2, white.source(), black.source());
    try std.testing.expectEqual(RefreshMode.a2, s1.effective_mode);
    try std.testing.expectEqual(@as(u16, 4), s1.aligned_rect.x);
    try std.testing.expectEqual(@as(u16, 12), s1.aligned_rect.width);
    try std.testing.expectEqual(@as(u16, 2), ctrl.ghosting_score);
    // Immediate idle power-down left HV off.
    try std.testing.expect(!ctrl.hv_powered);
    try std.testing.expectEqual(tps651851.PowerState.sleep, fx.pmic.state);

    // Second A2 pushes ghosting to 4 (threshold reached).
    _ = try ctrl.refreshRegion(r, .a2, black.source(), white.source());
    try std.testing.expectEqual(@as(u16, 4), ctrl.ghosting_score);
    try std.testing.expect(ctrl.needsFullRefresh());

    // Next DU automatically promotes to GC16 and resets ghosting counter to 0.
    const s3 = try ctrl.refreshRegion(r, .du, white.source(), black.source());
    try std.testing.expectEqual(RefreshMode.gc16, s3.effective_mode);
    try std.testing.expectEqual(@as(u16, 0), ctrl.ghosting_score);
}

test "ed060khe temperature-indexed LUT adjusts phases and rejects extreme temperatures" {
    var fx = PanelTestFixture{};
    const dev = try fx.init(25);

    var ctrl = Controller{
        .pmic = &fx.pmic,
        .transport = fx.transport.interface(),
        .clock = fx.clk.interface(),
    };

    const white = SolidFrame{ .gray4 = 15 };
    const black = SolidFrame{ .gray4 = 0 };
    const r = Rect{ .x = 0, .y = 0, .width = 16, .height = 2 };

    const warm_stats = try ctrl.refreshRegion(r, .gc16, white.source(), black.source());
    try std.testing.expectEqual(@as(u8, 3), warm_stats.temp_band);

    // Cold panel (-2 C) uses band 0 with more drive phases than room temperature.
    dev.regs[@backingInt(tps651851.Reg.tmst_value)] = @bitCast(@as(i8, -2));
    const cold_stats = try ctrl.refreshRegion(r, .gc16, black.source(), white.source());
    try std.testing.expectEqual(@as(u8, 0), cold_stats.temp_band);
    try std.testing.expect(cold_stats.phases_driven > warm_stats.phases_driven);

    // Out-of-spec temperature (+65 C) refuses refresh before enabling HV.
    dev.regs[@backingInt(tps651851.Reg.tmst_value)] = 65;
    try std.testing.expectError(error.TemperatureOutOfRange, ctrl.refreshRegion(r, .gc16, white.source(), black.source()));
    try std.testing.expect(!ctrl.hv_powered);
}

test "ed060khe guarantees safe HV power-down on mid-refresh error and idle timeout" {
    var fx = PanelTestFixture{};
    _ = try fx.init(22);

    var ctrl = Controller{
        .pmic = &fx.pmic,
        .transport = fx.transport.interface(),
        .clock = fx.clk.interface(),
        .config = .{ .idle_powerdown_ms = 500 },
    };

    const white = SolidFrame{ .gray4 = 15 };
    const black = SolidFrame{ .gray4 = 0 };
    const r = Rect{ .x = 0, .y = 0, .width = 16, .height = 4 };

    // Normal refresh with idle_powerdown_ms=500 keeps HV warm until pollIdle timeout.
    _ = try ctrl.refreshRegion(r, .du, white.source(), black.source());
    try std.testing.expect(ctrl.hv_powered);
    try std.testing.expect(!try ctrl.pollIdle());
    fx.clk.advance(500);
    try std.testing.expect(try ctrl.pollIdle());
    try std.testing.expect(!ctrl.hv_powered);
    try std.testing.expectEqual(tps651851.PowerState.sleep, fx.pmic.state);

    // Inject transport failure mid-refresh -> must execute emergency HV shutdown.
    fx.transport.fail_on_line = fx.transport.lines_written + 2;
    try std.testing.expectError(error.TransferFailed, ctrl.refreshRegion(r, .du, black.source(), white.source()));
    try std.testing.expect(!ctrl.hv_powered);
    try std.testing.expect(!fx.vcom_ctrl.state);
    try std.testing.expect(!fx.pwrup.state);
}

test "ed060khe supports custom LUT provider and aborts safely on mid-refresh PMIC PG drop" {
    var fx = PanelTestFixture{};
    const dev = try fx.init(20);

    const CustomLut = struct {
        select_calls: u32 = 0,
        last_temp: i8 = 0,

        fn select(ctx: ?*const anyopaque, mode: RefreshMode, temp_c: i8) LutError!LutDescriptor {
            const self: *@This() = @ptrCast(@alignCast(@constCast(ctx.?)));
            self.select_calls += 1;
            self.last_temp = temp_c;
            return .{
                .mode = mode,
                .temp_band = 2,
                .phase_count = 3,
                .frame_period_us = 12_000,
                .phase_fn = struct {
                    fn p(_: ?*const anyopaque, prev: u4, next: u4, _: u8) PhaseDrive {
                        return if (prev == next) .nop else .black;
                    }
                }.p,
            };
        }
    };
    var custom = CustomLut{};
    var ctrl = Controller{
        .pmic = &fx.pmic,
        .transport = fx.transport.interface(),
        .lut_provider = .{ .ptr = &custom, .selectFn = CustomLut.select },
        .clock = fx.clk.interface(),
    };

    const white = SolidFrame{ .gray4 = 15 };
    const black = SolidFrame{ .gray4 = 0 };
    const r = Rect{ .x = 0, .y = 0, .width = 8, .height = 2 };

    const stats = try ctrl.refreshRegion(r, .glr16, white.source(), black.source());
    try std.testing.expectEqual(@as(u32, 1), custom.select_calls);
    try std.testing.expectEqual(@as(i8, 20), custom.last_temp);
    try std.testing.expectEqual(@as(u8, 3), stats.phases_driven);

    // Power up once, then drop PG before refresh phase 0 -> PmicFaultDuringRefresh + emergency shutdown.
    try fx.pmic.powerUp();
    ctrl.hv_powered = true;
    dev.regs[@backingInt(tps651851.Reg.pg)] = 0x00;
    try std.testing.expectError(error.PmicFaultDuringRefresh, ctrl.refreshRegion(r, .du, white.source(), black.source()));
    try std.testing.expect(!ctrl.hv_powered);
    try std.testing.expect(!fx.vcom_ctrl.state);
    try std.testing.expect(!fx.pwrup.state);
}
