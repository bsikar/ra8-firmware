//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TI TPS61052 (`TPS61052DRCT`, `0x33` on `I2C_PWR` / `IIC2_A`) camera flash
//! and torch LED driver.
//!
//! Hardware facts (`bsikar/ra8-hardware`):
//! - 7-bit I2C address: `0x33`, fed from `+3V3_SYS`
//! - `FLASH_STROBE` (`P206/B15`) -> `FLASH_SYNC` (`100k` PD; LOW = torch, HIGH = flash)
//! - Power budget: `100 mA` continuous torch / `500 mA` `200 ms` flash peak
//! - Enforces hardware `STIM` safety-timer clamp, software timeout auto-shutoff,
//!   mandatory flash cooldown, and thermal lockout with hysteresis.

const std = @import("std");
const bus = @import("bus.zig");
const mock_bus = @import("mock_bus.zig");

/// Primary 7-bit I2C address of TPS61052DRCT on `I2C_PWR`.
pub const default_addr: u7 = 0x33;

/// Absolute hardware safety ceiling on single flash pulse duration (ms).
pub const hard_max_flash_ms: u16 = 500;
/// Default board power-budget flash pulse ceiling (ms).
pub const default_max_flash_ms: u16 = 200;
/// Default board power-budget current ceilings (mA).
pub const default_max_torch_ma: u16 = 100;
pub const default_max_flash_ma: u16 = 500;
/// Default mandatory cooldown between consecutive flash strobes (ms).
pub const default_cooldown_ms: u32 = 1_000;
/// Default thermal lockout trip and hysteresis release thresholds (°C).
pub const default_thermal_lockout_c: i8 = 55;
pub const default_thermal_release_c: i8 = 45;

/// TPS61052 register map (`SLVS525`).
pub const Reg = enum(u8) {
    reg0 = 0x00,
    reg1 = 0x01,
    reg2 = 0x02,
    reg3 = 0x03,
};

/// Operating mode encoded in `REG0[7:6]` and `REG1[7:6]`.
pub const Mode = enum(u2) {
    shutdown = 0b00,
    torch = 0b01,
    torch_and_flash = 0b10,
    flash_only = 0b11,
};

/// Discrete TPS61052 torch current steps (`REG0[2:0]`).
pub const TorchCurrent = enum(u3) {
    ma0 = 0b000,
    ma50 = 0b001,
    ma75 = 0b010,
    ma100 = 0b011,
    ma150 = 0b100,
    ma200 = 0b101,
    ma250 = 0b110,
    ma300 = 0b111,

    pub fn toMa(self: TorchCurrent) u16 {
        return switch (self) {
            .ma0 => 0,
            .ma50 => 50,
            .ma75 => 75,
            .ma100 => 100,
            .ma150 => 150,
            .ma200 => 200,
            .ma250 => 250,
            .ma300 => 300,
        };
    }

    /// Select the highest discrete torch step `<= min(requested_ma, max_ma)`.
    pub fn fromMaClamped(requested_ma: u16, max_ma: u16) TorchCurrent {
        const cap = @min(requested_ma, max_ma);
        const ordered = [_]TorchCurrent{ .ma300, .ma250, .ma200, .ma150, .ma100, .ma75, .ma50, .ma0 };
        for (ordered) |step| {
            if (step.toMa() <= cap) return step;
        }
        return .ma0;
    }
};

/// Discrete TPS61052 flash strobe current steps (`REG1[2:0]`).
pub const FlashCurrent = enum(u3) {
    ma150 = 0b000,
    ma200 = 0b001,
    ma300 = 0b010,
    ma400 = 0b011,
    ma500 = 0b100,
    ma700 = 0b101,
    ma900 = 0b110,
    ma1200 = 0b111,

    pub fn toMa(self: FlashCurrent) u16 {
        return switch (self) {
            .ma150 => 150,
            .ma200 => 200,
            .ma300 => 300,
            .ma400 => 400,
            .ma500 => 500,
            .ma700 => 700,
            .ma900 => 900,
            .ma1200 => 1200,
        };
    }

    /// Select the highest discrete flash step `<= min(requested_ma, max_ma)`.
    pub fn fromMaClamped(requested_ma: u16, max_ma: u16) FlashCurrent {
        const cap = @min(requested_ma, max_ma);
        const ordered = [_]FlashCurrent{ .ma1200, .ma900, .ma700, .ma500, .ma400, .ma300, .ma200, .ma150 };
        for (ordered) |step| {
            if (step.toMa() <= cap) return step;
        }
        return .ma150;
    }
};

/// Encoded hardware safety timer (`REG2[3:0]`, ~66.6 ms per step up to 1066 ms).
pub const SafetyTimerCode = struct {
    nibble: u4,
    hw_limit_ms: u16,
    sw_limit_ms: u16,
};

/// Encode a requested flash duration into both hardware `STIM[3:0]` and clamped software limit.
pub fn encodeSafetyTimer(requested_ms: u16, max_ms: u16) SafetyTimerCode {
    const hard_cap = @min(max_ms, hard_max_flash_ms);
    const sw_clamped = @min(requested_ms, hard_cap);
    const step_ms: u16 = 67;
    const raw_steps: u16 = if (sw_clamped == 0) 0 else (sw_clamped - 1) / step_ms;
    const nibble: u4 = @intCast(@min(raw_steps, 15));
    return .{
        .nibble = nibble,
        .hw_limit_ms = (@as(u16, nibble) + 1) * step_ms,
        .sw_limit_ms = sw_clamped,
    };
}

/// Decoded `REG3` fault and status flags.
pub const FaultFlags = struct {
    raw: u8 = 0,

    pub const led_short: u8 = 1 << 7;
    pub const led_open: u8 = 1 << 6;
    pub const thermal_shutdown: u8 = 1 << 5;
    pub const ovp: u8 = 1 << 4;
    pub const safety_timeout: u8 = 1 << 3;
    pub const uvlo: u8 = 1 << 2;

    pub fn hasLedShort(self: FaultFlags) bool {
        return (self.raw & led_short) != 0;
    }
    pub fn hasLedOpen(self: FaultFlags) bool {
        return (self.raw & led_open) != 0;
    }
    pub fn hasThermalShutdown(self: FaultFlags) bool {
        return (self.raw & thermal_shutdown) != 0;
    }
    pub fn hasOvp(self: FaultFlags) bool {
        return (self.raw & ovp) != 0;
    }
    pub fn hasSafetyTimeout(self: FaultFlags) bool {
        return (self.raw & safety_timeout) != 0;
    }
    pub fn hasUvlo(self: FaultFlags) bool {
        return (self.raw & uvlo) != 0;
    }
    pub fn hasCriticalFault(self: FaultFlags) bool {
        return self.hasLedShort() or self.hasThermalShutdown() or self.hasOvp() or self.hasUvlo();
    }
};

/// Result returned when triggering a flash strobe.
pub const FlashResult = struct {
    effective_ma: u16,
    effective_duration_ms: u16,
    hw_timer_ms: u16,
};

/// TPS61052 driver configuration.
pub const Config = struct {
    addr: u7 = default_addr,
    max_torch_ma: u16 = default_max_torch_ma,
    max_flash_ma: u16 = default_max_flash_ma,
    max_flash_ms: u16 = default_max_flash_ms,
    cooldown_ms: u32 = default_cooldown_ms,
    thermal_lockout_c: i8 = default_thermal_lockout_c,
    thermal_release_c: i8 = default_thermal_release_c,
};

/// Errors produced by `tps61052.Driver`.
pub const Error = error{
    InvalidConfig,
    NotInitialized,
    InvalidDuration,
    ThermalLockout,
    CooldownActive,
    HardwareFault,
} || bus.I2cError || bus.GpioError;

/// TI TPS61052 camera flash/torch LED driver.
pub const Driver = struct {
    i2c: bus.I2cBus,
    strobe: bus.GpioPin,
    clock: bus.Clock,
    config: Config = .{},

    initialized: bool = false,
    mode: Mode = .shutdown,
    flash_active: bool = false,
    flash_start_ms: u64 = 0,
    flash_limit_ms: u16 = 0,
    last_flash_end_ms: u64 = 0,
    has_flashed: bool = false,
    thermal_locked: bool = false,
    hw_thermal_fault: bool = false,
    last_temp_c: i8 = 25,
    last_faults: FaultFlags = .{},

    /// Validate safety limits, drive `FLASH_STROBE` LOW, place chip in shutdown,
    /// and program default clamped `STIM` safety timer.
    pub fn init(self: *Driver) Error!void {
        if (self.config.max_flash_ms == 0 or self.config.max_flash_ms > hard_max_flash_ms) {
            return error.InvalidConfig;
        }
        if (self.config.thermal_release_c >= self.config.thermal_lockout_c) {
            return error.InvalidConfig;
        }
        if (self.config.max_flash_ma < 150) return error.InvalidConfig;

        try self.strobe.setLow();
        try self.writeReg(.reg0, encodeReg0(.shutdown, .ma0));
        try self.writeReg(.reg1, encodeReg1(.shutdown, .ma150));
        const timer = encodeSafetyTimer(self.config.max_flash_ms, self.config.max_flash_ms);
        try self.writeReg(.reg2, @as(u8, timer.nibble));
        self.last_faults = .{ .raw = try self.readReg(.reg3) };

        self.initialized = true;
        self.mode = .shutdown;
        self.flash_active = false;
        self.thermal_locked = false;
        self.hw_thermal_fault = self.last_faults.hasThermalShutdown();
        if (self.hw_thermal_fault) self.thermal_locked = true;
    }

    /// Feed board/LED thermal telemetry (`TMP1075` or PMIC die temp).
    /// Immediately extinguishes active torch/flash and latches lockout at `>= thermal_lockout_c`.
    pub fn updateThermal(self: *Driver, temp_c: i8) Error!void {
        if (!self.initialized) return error.NotInitialized;
        self.last_temp_c = temp_c;
        if (temp_c >= self.config.thermal_lockout_c) {
            self.thermal_locked = true;
            self.emergencyOff();
            return error.ThermalLockout;
        }
        if (self.thermal_locked and !self.hw_thermal_fault and temp_c <= self.config.thermal_release_c) {
            self.thermal_locked = false;
        }
    }

    /// Enable continuous torch mode (clamped to `config.max_torch_ma`).
    pub fn enableTorch(self: *Driver, requested_ma: u16) Error!u16 {
        if (!self.initialized) return error.NotInitialized;
        if (self.thermal_locked) return error.ThermalLockout;

        const faults = try self.inspectFaults();
        if (faults.hasThermalShutdown()) return error.ThermalLockout;
        if (faults.hasCriticalFault()) return error.HardwareFault;

        const step = TorchCurrent.fromMaClamped(requested_ma, self.config.max_torch_ma);
        try self.strobe.setLow();
        if (step == .ma0) {
            try self.writeReg(.reg0, encodeReg0(.shutdown, .ma0));
            self.mode = .shutdown;
            return 0;
        }
        try self.writeReg(.reg0, encodeReg0(.torch, step));
        self.mode = .torch;
        self.flash_active = false;
        return step.toMa();
    }

    /// Trigger a safety-clamped camera flash strobe.
    pub fn triggerFlash(self: *Driver, requested_ma: u16, requested_ms: u16) Error!FlashResult {
        if (!self.initialized) return error.NotInitialized;
        if (requested_ms == 0) return error.InvalidDuration;
        if (self.thermal_locked) return error.ThermalLockout;

        const now = self.clock.nowMs();
        if (self.has_flashed and (now - self.last_flash_end_ms) < self.config.cooldown_ms) {
            return error.CooldownActive;
        }

        const faults = try self.inspectFaults();
        if (faults.hasThermalShutdown()) return error.ThermalLockout;
        if (faults.hasCriticalFault()) return error.HardwareFault;

        const step = FlashCurrent.fromMaClamped(requested_ma, self.config.max_flash_ma);
        const timer = encodeSafetyTimer(requested_ms, self.config.max_flash_ms);

        errdefer self.emergencyOff();

        // Program hardware safety timer BEFORE enabling flash output.
        try self.writeReg(.reg2, @as(u8, timer.nibble));
        try self.writeReg(.reg1, encodeReg1(.flash_only, step));
        try self.writeReg(.reg0, encodeReg0(.flash_only, .ma0));
        try self.strobe.setHigh();

        self.mode = .flash_only;
        self.flash_active = true;
        self.flash_start_ms = now;
        self.flash_limit_ms = timer.sw_limit_ms;

        return .{
            .effective_ma = step.toMa(),
            .effective_duration_ms = timer.sw_limit_ms,
            .hw_timer_ms = timer.hw_limit_ms,
        };
    }

    /// Poll active flash timer and hardware fault flags.
    /// Auto-extinguishes flash when clamped timeout expires or hardware fault trips.
    /// Returns `true` if flash strobe remains active.
    pub fn poll(self: *Driver) Error!bool {
        if (!self.initialized) return error.NotInitialized;

        const faults = try self.inspectFaults();
        if (faults.hasThermalShutdown()) {
            self.emergencyOff();
            return error.ThermalLockout;
        }
        if (faults.hasCriticalFault()) {
            self.emergencyOff();
            return error.HardwareFault;
        }
        if (!self.flash_active) return false;

        const now = self.clock.nowMs();
        if (faults.hasSafetyTimeout() or (now - self.flash_start_ms) >= self.flash_limit_ms) {
            try self.shutdown();
            return false;
        }
        return true;
    }

    /// Cleanly shut down torch/flash output and record cooldown timestamp if flash was active.
    pub fn shutdown(self: *Driver) Error!void {
        if (!self.initialized) return error.NotInitialized;
        const was_flash = self.flash_active;
        try self.strobe.setLow();
        try self.writeReg(.reg0, encodeReg0(.shutdown, .ma0));
        self.mode = .shutdown;
        self.flash_active = false;
        if (was_flash) {
            self.last_flash_end_ms = self.clock.nowMs();
            self.has_flashed = true;
        }
    }

    /// Best-effort non-failing emergency shutoff.
    pub fn emergencyOff(self: *Driver) void {
        const was_flash = self.flash_active;
        self.strobe.setLow() catch {};
        self.writeReg(.reg0, encodeReg0(.shutdown, .ma0)) catch {};
        self.mode = .shutdown;
        self.flash_active = false;
        if (was_flash) {
            self.last_flash_end_ms = self.clock.nowMs();
            self.has_flashed = true;
        }
    }

    /// Read `REG3` faults and attempt to clear latched hardware thermal lockout once cooled.
    pub fn clearFaults(self: *Driver) Error!FaultFlags {
        if (!self.initialized) return error.NotInitialized;
        const faults = FaultFlags{ .raw = try self.readReg(.reg3) };
        self.last_faults = faults;
        self.hw_thermal_fault = faults.hasThermalShutdown();
        if (!self.hw_thermal_fault and self.last_temp_c <= self.config.thermal_release_c) {
            self.thermal_locked = false;
        }
        return faults;
    }

    fn inspectFaults(self: *Driver) bus.I2cError!FaultFlags {
        const faults = FaultFlags{ .raw = try self.readReg(.reg3) };
        self.last_faults = faults;
        if (faults.hasThermalShutdown()) {
            self.hw_thermal_fault = true;
            self.thermal_locked = true;
        }
        return faults;
    }

    fn encodeReg0(mode: Mode, torch: TorchCurrent) u8 {
        return (@as(u8, @backingInt(mode)) << 6) | @as(u8, @backingInt(torch));
    }

    fn encodeReg1(mode: Mode, flash: FlashCurrent) u8 {
        return (@as(u8, @backingInt(mode)) << 6) | @as(u8, @backingInt(flash));
    }

    fn writeReg(self: *Driver, reg: Reg, val: u8) bus.I2cError!void {
        return self.i2c.writeReg(self.config.addr, @backingInt(reg), val);
    }

    fn readReg(self: *Driver, reg: Reg) bus.I2cError!u8 {
        return self.i2c.readReg(self.config.addr, @backingInt(reg));
    }
};

test "tps61052 clamps flash current and duration, enforces timeout auto-shutoff and cooldown" {
    var clk = mock_bus.MockClock{};
    var strobe = mock_bus.MockGpio{ .id = 20, .state = false, .clock = &clk };
    var i2c = mock_bus.MockI2c{ .clock = &clk };
    const dev = i2c.addDevice(default_addr);
    dev.read_clear_mask[@backingInt(Reg.reg3)] = 0xFF;

    var drv = Driver{
        .i2c = i2c.interface(),
        .strobe = strobe.interface(),
        .clock = clk.interface(),
        .config = .{
            .max_torch_ma = 100,
            .max_flash_ma = 500,
            .max_flash_ms = 200,
            .cooldown_ms = 1000,
        },
    };
    try drv.init();

    // Torch clamps 250 mA request down to 100 mA budget cap.
    try std.testing.expectEqual(@as(u16, 100), try drv.enableTorch(250));
    try std.testing.expectEqual(Mode.torch, drv.mode);
    try std.testing.expect(!strobe.state);

    // Flash request (1200 mA, 5000 ms) must clamp to (500 mA, 200 ms).
    const res = try drv.triggerFlash(1200, 5000);
    try std.testing.expectEqual(@as(u16, 500), res.effective_ma);
    try std.testing.expectEqual(@as(u16, 200), res.effective_duration_ms);
    try std.testing.expect(res.hw_timer_ms <= 201);
    try std.testing.expect(strobe.state);
    try std.testing.expect(drv.flash_active);

    // Still active at 150 ms; auto-extinguishes at 200 ms.
    clk.advance(150);
    try std.testing.expect(try drv.poll());
    try std.testing.expect(strobe.state);

    clk.advance(50);
    try std.testing.expect(!try drv.poll());
    try std.testing.expect(!strobe.state);
    try std.testing.expectEqual(Mode.shutdown, drv.mode);

    // Immediate re-trigger blocked by cooldown until 1000 ms elapses.
    try std.testing.expectError(error.CooldownActive, drv.triggerFlash(300, 100));
    clk.advance(999);
    try std.testing.expectError(error.CooldownActive, drv.triggerFlash(300, 100));
    clk.advance(1);
    const res2 = try drv.triggerFlash(300, 100);
    try std.testing.expectEqual(@as(u16, 300), res2.effective_ma);
    try std.testing.expectEqual(@as(u16, 100), res2.effective_duration_ms);
    try drv.shutdown();
}

test "tps61052 enforces thermal lockout with hysteresis and hardware fault shutoff" {
    var clk = mock_bus.MockClock{};
    var strobe = mock_bus.MockGpio{ .id = 20, .state = false, .clock = &clk };
    var i2c = mock_bus.MockI2c{ .clock = &clk };
    const dev = i2c.addDevice(default_addr);
    dev.read_clear_mask[@backingInt(Reg.reg3)] = 0xFF;

    var drv = Driver{
        .i2c = i2c.interface(),
        .strobe = strobe.interface(),
        .clock = clk.interface(),
        .config = .{ .thermal_lockout_c = 55, .thermal_release_c = 45 },
    };
    try drv.init();

    // Activate flash, then trip board thermal lockout at 56 C -> immediate shutoff.
    _ = try drv.triggerFlash(400, 150);
    try std.testing.expect(strobe.state);
    try std.testing.expectError(error.ThermalLockout, drv.updateThermal(56));
    try std.testing.expect(!strobe.state);
    try std.testing.expect(drv.thermal_locked);

    // Refuses torch and flash while still in hysteresis band (50 C > 45 C).
    try drv.updateThermal(50);
    try std.testing.expect(drv.thermal_locked);
    try std.testing.expectError(error.ThermalLockout, drv.enableTorch(75));
    clk.advance(2000);
    try std.testing.expectError(error.ThermalLockout, drv.triggerFlash(300, 100));

    // Cooling to 45 C releases thermal lockout.
    try drv.updateThermal(45);
    try std.testing.expect(!drv.thermal_locked);
    try std.testing.expectEqual(@as(u16, 75), try drv.enableTorch(75));

    // Hardware thermal shutdown flag in REG3 during poll immediately shuts down and locks out.
    dev.regs[@backingInt(Reg.reg3)] = FaultFlags.thermal_shutdown;
    try std.testing.expectError(error.ThermalLockout, drv.poll());
    try std.testing.expect(drv.thermal_locked);
    try std.testing.expectEqual(Mode.shutdown, drv.mode);

    // Reading REG3 cleared the HW fault bit; calling clearFaults while cool unlocks.
    _ = try drv.clearFaults();
    try std.testing.expect(!drv.thermal_locked);
}

test "tps61052 rejects invalid config/duration and handles hardware safety timeout & LED short" {
    var clk = mock_bus.MockClock{};
    var strobe = mock_bus.MockGpio{ .id = 20, .state = false, .clock = &clk };
    var i2c = mock_bus.MockI2c{ .clock = &clk };
    const dev = i2c.addDevice(default_addr);
    dev.read_clear_mask[@backingInt(Reg.reg3)] = 0xFF;

    // Exceeding hard_max_flash_ms (500 ms) fails init.
    var bad_cfg = Driver{
        .i2c = i2c.interface(),
        .strobe = strobe.interface(),
        .clock = clk.interface(),
        .config = .{ .max_flash_ms = 600 },
    };
    try std.testing.expectError(error.InvalidConfig, bad_cfg.init());

    var drv = Driver{
        .i2c = i2c.interface(),
        .strobe = strobe.interface(),
        .clock = clk.interface(),
    };
    try drv.init();

    try std.testing.expectError(error.InvalidDuration, drv.triggerFlash(300, 0));
    try std.testing.expectEqual(@as(u16, 0), try drv.enableTorch(0));
    try std.testing.expectEqual(Mode.shutdown, drv.mode);

    // Hardware safety timeout flag during poll extinguishes flash early.
    _ = try drv.triggerFlash(400, 200);
    dev.regs[@backingInt(Reg.reg3)] = FaultFlags.safety_timeout;
    try std.testing.expect(!try drv.poll());
    try std.testing.expect(!strobe.state);
    try std.testing.expectEqual(Mode.shutdown, drv.mode);

    // LED short fault during poll triggers emergencyOff and returns HardwareFault.
    clk.advance(1500);
    _ = try drv.triggerFlash(300, 100);
    dev.regs[@backingInt(Reg.reg3)] = FaultFlags.led_short;
    try std.testing.expectError(error.HardwareFault, drv.poll());
    try std.testing.expect(!strobe.state);
}
