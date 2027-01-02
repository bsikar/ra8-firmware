//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XMOS XU316-1024-QF60B-C24 USB Audio Class 2 (UAC2) bridge control/status
//! driver (`I2C_SENS` 7-bit address `0x42`) with `USB2512B-AEZG` 2-port USB-HS
//! hub reset handoff (`USB_HUB_RESET_N`) and MCLK oscillator family selection
//! (`XU_CLK_SEL`: 0 = 45.1584 MHz, 1 = 49.152 MHz).

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_i2c_addr: u7 = 0x42;
pub const expected_magic: u8 = 0x31;
pub const expected_protocol_ver: u8 = 0x01;

/// Firmware-defined RA8P1 <-> XU316 I2C control/status register map (`0x42`).
pub const reg = struct {
    pub const magic: u8 = 0x00;
    pub const protocol_ver: u8 = 0x01;
    pub const status: u8 = 0x02;
    pub const command: u8 = 0x03;
    pub const audio_format: u8 = 0x04;
    pub const sample_rate: u8 = 0x05;
    pub const clock_cfg: u8 = 0x06;
    pub const host_vol_atten: u8 = 0x07;
    pub const error_code: u8 = 0x08;

    pub const status_ready_bit: u8 = 0x01;
    pub const status_usb_enum_bit: u8 = 0x02;
    pub const status_stream_active_bit: u8 = 0x04;
    pub const status_clock_locked_bit: u8 = 0x08;
    pub const status_host_muted_bit: u8 = 0x10;
    pub const status_fault_bit: u8 = 0x80;

    pub const cmd_standby: u8 = 0x00;
    pub const cmd_usb_dac_active: u8 = 0x01;
    pub const cmd_apply_clock: u8 = 0x02;
    pub const cmd_soft_reset: u8 = 0x80;
};

pub const Error = bus.I2cError || bus.GpioError || error{
    UnexpectedMagic,
    UnsupportedProtocol,
    ReadyTimeout,
    ClockLockTimeout,
    HardwareFault,
    InvalidState,
    InvalidFormat,
};

pub const MclkFamily = enum(u1) {
    /// 45.1584 MHz oscillator family (`XU_CLK_SEL = LOW`: 44.1k..705.6k, DSD64..512).
    m45_1584_mhz = 0,
    /// 49.152 MHz oscillator family (`XU_CLK_SEL = HIGH`: 48k..768k).
    m49_152_mhz = 1,
};

pub const ClockSource = enum(u2) {
    internal_osc = 0,
    usb_async_sof = 1,
    external = 2,
};

pub const Uac2Format = enum(u8) {
    none = 0,
    pcm_16 = 1,
    pcm_24 = 2,
    pcm_32 = 3,
    dop = 4,
    dsd_native = 5,

    pub fn fromReg(val: u8) ?Uac2Format {
        return switch (val) {
            0 => .none,
            1 => .pcm_16,
            2 => .pcm_24,
            3 => .pcm_32,
            4 => .dop,
            5 => .dsd_native,
            else => null,
        };
    }
};

pub const Uac2Rate = enum(u8) {
    none = 0,
    pcm_44k1 = 1,
    pcm_48k = 2,
    pcm_88k2 = 3,
    pcm_96k = 4,
    pcm_176k4 = 5,
    pcm_192k = 6,
    pcm_352k8 = 7,
    pcm_384k = 8,
    pcm_705k6 = 9,
    pcm_768k = 10,
    dsd64 = 11,
    dsd128 = 12,
    dsd256 = 13,
    dsd512 = 14,

    pub fn fromReg(val: u8) ?Uac2Rate {
        return switch (val) {
            0 => .none,
            1 => .pcm_44k1,
            2 => .pcm_48k,
            3 => .pcm_88k2,
            4 => .pcm_96k,
            5 => .pcm_176k4,
            6 => .pcm_192k,
            7 => .pcm_352k8,
            8 => .pcm_384k,
            9 => .pcm_705k6,
            10 => .pcm_768k,
            11 => .dsd64,
            12 => .dsd128,
            13 => .dsd256,
            14 => .dsd512,
            else => null,
        };
    }

    pub fn mclkFamily(self: Uac2Rate) MclkFamily {
        return switch (self) {
            .pcm_44k1,
            .pcm_88k2,
            .pcm_176k4,
            .pcm_352k8,
            .pcm_705k6,
            .dsd64,
            .dsd128,
            .dsd256,
            .dsd512,
            => .m45_1584_mhz,
            else => .m49_152_mhz,
        };
    }

    pub fn hz(self: Uac2Rate) u32 {
        return switch (self) {
            .none => 0,
            .pcm_44k1 => 44_100,
            .pcm_48k => 48_000,
            .pcm_88k2 => 88_200,
            .pcm_96k => 96_000,
            .pcm_176k4 => 176_400,
            .pcm_192k => 192_000,
            .pcm_352k8 => 352_800,
            .pcm_384k => 384_000,
            .pcm_705k6 => 705_600,
            .pcm_768k => 768_000,
            .dsd64 => 2_822_400,
            .dsd128 => 5_644_800,
            .dsd256 => 11_289_600,
            .dsd512 => 22_579_200,
        };
    }
};

pub const BridgeMode = enum(u8) {
    off,
    usb_dac_active,
    fault,
};

pub const BridgeStatus = struct {
    ready: bool,
    usb_enumerated: bool,
    stream_active: bool,
    clock_locked: bool,
    host_muted: bool,
    fault: bool,
    format: Uac2Format,
    rate: Uac2Rate,
    mclk_family: MclkFamily,
    host_vol_half_db: u8,
    error_code: u8,
};

pub const Pins = struct {
    /// `XU_CORE_EN` (+0.9V core buck enable, sequenced after +1.8V_SYS).
    core_en: bus.GpioPin,
    /// `XU_RESET_N` (active-low XU316 reset).
    reset_n: bus.GpioPin,
    /// `XU_CLK_SEL` (0 = 45.1584 MHz, 1 = 49.152 MHz).
    clk_sel: bus.GpioPin,
    /// `USB_HUB_RESET_N` (active-low Microchip USB2512B 2-port HS hub reset).
    hub_reset_n: bus.GpioPin,
    /// Optional active-low host interrupt (`XU_INT_N`).
    int_n: ?bus.GpioPin = null,
};

pub const Config = struct {
    i2c_addr: u7 = default_i2c_addr,
    hub_reset_pulse_ms: u32 = 10,
    core_settle_ms: u32 = 15,
    reset_release_ms: u32 = 25,
    ready_timeout_ms: u32 = 250,
    lock_timeout_ms: u32 = 100,
    default_clock_source: ClockSource = .usb_async_sof,
};

pub const Xu316Usb = struct {
    i2c: bus.I2cBus,
    clock: bus.Clock,
    pins: Pins,
    cfg: Config,
    mode: BridgeMode = .off,
    mclk_family: MclkFamily = .m49_152_mhz,
    clock_source: ClockSource = .usb_async_sof,

    pub fn init(i2c: bus.I2cBus, clock: bus.Clock, pins: Pins, cfg: Config) Error!Xu316Usb {
        var self = Xu316Usb{
            .i2c = i2c,
            .clock = clock,
            .pins = pins,
            .cfg = cfg,
            .clock_source = cfg.default_clock_source,
        };
        // Hold XU316 safely off while leaving USB2512B hub active for RA8P1 Port 1.
        try self.pins.reset_n.setLow();
        try self.pins.core_en.setLow();
        try self.pins.clk_sel.setHigh();
        try self.pins.hub_reset_n.setHigh();
        return self;
    }

    /// Cleanly transitions into USB-DAC mode by holding `USB_HUB_RESET_N` low,
    /// powering up `XU_CORE_EN` and releasing `XU_RESET_N`, verifying XU316
    /// I2C readiness, enabling UAC2 mode, and releasing `USB_HUB_RESET_N` so
    /// Port 1 (RA8P1) and Port 2 (XU316) enumerate together on USB-C.
    pub fn enterUsbDacMode(self: *Xu316Usb) Error!void {
        try self.pins.hub_reset_n.setLow();
        try self.pins.reset_n.setLow();
        try self.pins.core_en.setHigh();
        self.clock.delayMs(self.cfg.core_settle_ms);

        try self.pins.clk_sel.writeBool(self.mclk_family == .m49_152_mhz);
        self.clock.delayMs(self.cfg.hub_reset_pulse_ms);

        try self.pins.reset_n.setHigh();
        self.clock.delayMs(self.cfg.reset_release_ms);

        self.bringUpI2c() catch |err| {
            self.recoverSafeOff();
            return err;
        };

        try self.pins.hub_reset_n.setHigh();
        self.mode = .usb_dac_active;
    }

    /// Exits USB-DAC mode by signaling standby, resetting `USB2512B`, powering
    /// down XU316 cleanly, and releasing `USB_HUB_RESET_N` so Port 1 RA8P1
    /// USBHS continues operating cleanly.
    pub fn exitUsbDacMode(self: *Xu316Usb) Error!void {
        if (self.mode == .usb_dac_active) {
            self.i2c.writeReg(self.cfg.i2c_addr, reg.command, reg.cmd_standby) catch {};
        }
        try self.pins.hub_reset_n.setLow();
        try self.pins.reset_n.setLow();
        try self.pins.core_en.setLow();
        self.clock.delayMs(self.cfg.hub_reset_pulse_ms);
        try self.pins.hub_reset_n.setHigh();
        self.mode = .off;
    }

    pub fn readStatus(self: *const Xu316Usb) Error!BridgeStatus {
        if (self.mode == .off) return error.InvalidState;
        const st = try self.i2c.readReg(self.cfg.i2c_addr, reg.status);
        const fmt_raw = try self.i2c.readReg(self.cfg.i2c_addr, reg.audio_format);
        const rate_raw = try self.i2c.readReg(self.cfg.i2c_addr, reg.sample_rate);
        const vol = try self.i2c.readReg(self.cfg.i2c_addr, reg.host_vol_atten);
        const err_code = try self.i2c.readReg(self.cfg.i2c_addr, reg.error_code);

        const fmt = Uac2Format.fromReg(fmt_raw) orelse return error.InvalidFormat;
        const rate = Uac2Rate.fromReg(rate_raw) orelse return error.InvalidFormat;

        return .{
            .ready = (st & reg.status_ready_bit) != 0,
            .usb_enumerated = (st & reg.status_usb_enum_bit) != 0,
            .stream_active = (st & reg.status_stream_active_bit) != 0,
            .clock_locked = (st & reg.status_clock_locked_bit) != 0,
            .host_muted = (st & reg.status_host_muted_bit) != 0,
            .fault = (st & reg.status_fault_bit) != 0,
            .format = fmt,
            .rate = rate,
            .mclk_family = rate.mclkFamily(),
            .host_vol_half_db = vol,
            .error_code = err_code,
        };
    }

    /// Reads the host-negotiated UAC2 format and sample rate, selects the
    /// matching MCLK oscillator family (`XU_CLK_SEL`), applies the clock
    /// configuration, and waits for clock lock within `lock_timeout_ms`.
    pub fn negotiateClockAndFormat(self: *Xu316Usb) Error!BridgeStatus {
        if (self.mode != .usb_dac_active) return error.InvalidState;
        var st = try self.readStatus();
        if (st.fault) {
            self.mode = .fault;
            return error.HardwareFault;
        }
        if (st.format == .none or st.rate == .none) return error.InvalidFormat;

        const target_family = st.rate.mclkFamily();
        try self.pins.clk_sel.writeBool(target_family == .m49_152_mhz);
        self.mclk_family = target_family;

        const clk_reg: u8 = @as(u8, @backingInt(target_family)) |
            (@as(u8, @backingInt(self.clock_source)) << 1);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.clock_cfg, clk_reg);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.command, reg.cmd_apply_clock);

        const start = self.clock.nowMs();
        while (true) {
            const raw_st = try self.i2c.readReg(self.cfg.i2c_addr, reg.status);
            if ((raw_st & reg.status_fault_bit) != 0) {
                self.mode = .fault;
                return error.HardwareFault;
            }
            if ((raw_st & reg.status_clock_locked_bit) != 0) break;
            if (self.clock.elapsedMs(start) >= self.cfg.lock_timeout_ms) {
                return error.ClockLockTimeout;
            }
            self.clock.delayMs(1);
        }
        st = try self.readStatus();
        return st;
    }

    pub fn isInterruptAsserted(self: *const Xu316Usb) Error!bool {
        if (self.pins.int_n) |pin| {
            return !(try pin.readBool());
        }
        return false;
    }

    fn bringUpI2c(self: *Xu316Usb) Error!void {
        const magic = try self.i2c.readReg(self.cfg.i2c_addr, reg.magic);
        if (magic != expected_magic) return error.UnexpectedMagic;

        const ver = try self.i2c.readReg(self.cfg.i2c_addr, reg.protocol_ver);
        if (ver != expected_protocol_ver) return error.UnsupportedProtocol;

        const start = self.clock.nowMs();
        while (true) {
            const st = try self.i2c.readReg(self.cfg.i2c_addr, reg.status);
            if ((st & reg.status_fault_bit) != 0) return error.HardwareFault;
            if ((st & reg.status_ready_bit) != 0) break;
            if (self.clock.elapsedMs(start) >= self.cfg.ready_timeout_ms) {
                return error.ReadyTimeout;
            }
            self.clock.delayMs(2);
        }

        const clk_reg: u8 = @as(u8, @backingInt(self.mclk_family)) |
            (@as(u8, @backingInt(self.clock_source)) << 1);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.clock_cfg, clk_reg);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.command, reg.cmd_usb_dac_active);
    }

    fn recoverSafeOff(self: *Xu316Usb) void {
        self.pins.reset_n.setLow() catch {};
        self.pins.core_en.setLow() catch {};
        self.pins.hub_reset_n.setHigh() catch {};
        self.mode = .off;
    }
};

fn simulateXu316Cmd(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
    if (r == reg.command) {
        if (val == reg.cmd_usb_dac_active) {
            dev.regs[reg.status] |= reg.status_usb_enum_bit;
        } else if (val == reg.cmd_apply_clock) {
            dev.regs[reg.status] |= reg.status_clock_locked_bit;
        }
    }
}

test "XU316 USB-DAC handoff sequences USB2512B hub reset, core enable, and exit cleanly" {
    var log = mock.EventLog{};
    var clk = mock.MockClock{ .log = &log };
    var i2c = mock.MockI2cBus{ .clock = &clk, .log = &log };
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.regs[reg.magic] = expected_magic;
    dev.regs[reg.protocol_ver] = expected_protocol_ver;
    dev.regs[reg.status] = reg.status_ready_bit;
    dev.on_write = simulateXu316Cmd;

    var core_en = mock.MockGpioPin{ .id = 1, .clock = &clk, .log = &log };
    var reset_n = mock.MockGpioPin{ .id = 2, .clock = &clk, .log = &log };
    var clk_sel = mock.MockGpioPin{ .id = 3, .clock = &clk, .log = &log };
    var hub_rst = mock.MockGpioPin{ .id = 4, .clock = &clk, .log = &log };
    var int_n = mock.MockGpioPin{ .id = 5, .level = true };

    var xu = try Xu316Usb.init(
        i2c.i2cBus(),
        clk.clock(),
        .{
            .core_en = core_en.pin(),
            .reset_n = reset_n.pin(),
            .clk_sel = clk_sel.pin(),
            .hub_reset_n = hub_rst.pin(),
            .int_n = int_n.pin(),
        },
        .{},
    );
    log.clear();

    try xu.enterUsbDacMode();
    try std.testing.expectEqual(BridgeMode.usb_dac_active, xu.mode);
    try std.testing.expect(core_en.level);
    try std.testing.expect(reset_n.level);
    try std.testing.expect(hub_rst.level);

    // Verify ordering: HUB_RESET_N LOW -> CORE_EN HIGH -> XU_RESET_N HIGH -> HUB_RESET_N HIGH.
    var idx_hub_low: ?usize = null;
    var idx_core_high: ?usize = null;
    var idx_rst_high: ?usize = null;
    var idx_hub_high: ?usize = null;
    for (log.slice(), 0..) |ev, i| {
        if (ev.kind != .gpio_write) continue;
        if (ev.id == 4 and ev.value == 0 and idx_hub_low == null) idx_hub_low = i;
        if (ev.id == 1 and ev.value == 1 and idx_core_high == null) idx_core_high = i;
        if (ev.id == 2 and ev.value == 1 and idx_rst_high == null) idx_rst_high = i;
        if (ev.id == 4 and ev.value == 1) idx_hub_high = i;
    }
    try std.testing.expect(idx_hub_low.? < idx_core_high.?);
    try std.testing.expect(idx_core_high.? < idx_rst_high.?);
    try std.testing.expect(idx_rst_high.? < idx_hub_high.?);

    try xu.exitUsbDacMode();
    try std.testing.expectEqual(BridgeMode.off, xu.mode);
    try std.testing.expect(!core_en.level);
    try std.testing.expect(!reset_n.level);
    try std.testing.expect(hub_rst.level); // Hub released so RA8P1 Port 1 remains alive.
}

test "XU316 negotiates 44.1k/DSD512 vs 768k MCLK families and handles lock timeout" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.regs[reg.magic] = expected_magic;
    dev.regs[reg.protocol_ver] = expected_protocol_ver;
    dev.regs[reg.status] = reg.status_ready_bit;
    dev.on_write = simulateXu316Cmd;

    var core_en = mock.MockGpioPin{};
    var reset_n = mock.MockGpioPin{};
    var clk_sel = mock.MockGpioPin{};
    var hub_rst = mock.MockGpioPin{};

    var xu = try Xu316Usb.init(
        i2c.i2cBus(),
        clk.clock(),
        .{
            .core_en = core_en.pin(),
            .reset_n = reset_n.pin(),
            .clk_sel = clk_sel.pin(),
            .hub_reset_n = hub_rst.pin(),
        },
        .{ .lock_timeout_ms = 10 },
    );
    try xu.enterUsbDacMode();

    // Host switches to native DSD512 -> selects 45.1584 MHz (`clk_sel = false`).
    dev.regs[reg.audio_format] = @backingInt(Uac2Format.dsd_native);
    dev.regs[reg.sample_rate] = @backingInt(Uac2Rate.dsd512);
    dev.regs[reg.status] = reg.status_ready_bit | reg.status_usb_enum_bit | reg.status_stream_active_bit;
    const st_dsd = try xu.negotiateClockAndFormat();
    try std.testing.expect(st_dsd.clock_locked);
    try std.testing.expectEqual(MclkFamily.m45_1584_mhz, st_dsd.mclk_family);
    try std.testing.expect(!clk_sel.level);

    // Host switches to PCM 768 kHz -> selects 49.152 MHz (`clk_sel = true`).
    dev.regs[reg.audio_format] = @backingInt(Uac2Format.pcm_32);
    dev.regs[reg.sample_rate] = @backingInt(Uac2Rate.pcm_768k);
    dev.regs[reg.status] &= ~reg.status_clock_locked_bit;
    const st_pcm = try xu.negotiateClockAndFormat();
    try std.testing.expectEqual(@as(u32, 768_000), st_pcm.rate.hz());
    try std.testing.expectEqual(MclkFamily.m49_152_mhz, st_pcm.mclk_family);
    try std.testing.expect(clk_sel.level);

    // Clock lock timeout when XU316 never asserts clock_locked.
    dev.on_write = null;
    dev.regs[reg.status] &= ~reg.status_clock_locked_bit;
    try std.testing.expectError(error.ClockLockTimeout, xu.negotiateClockAndFormat());
}

test "XU316 bad magic and ready timeout recover core off and release USB hub" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.regs[reg.magic] = 0xFF;
    dev.regs[reg.protocol_ver] = expected_protocol_ver;

    var core_en = mock.MockGpioPin{};
    var reset_n = mock.MockGpioPin{};
    var clk_sel = mock.MockGpioPin{};
    var hub_rst = mock.MockGpioPin{};

    var xu = try Xu316Usb.init(
        i2c.i2cBus(),
        clk.clock(),
        .{
            .core_en = core_en.pin(),
            .reset_n = reset_n.pin(),
            .clk_sel = clk_sel.pin(),
            .hub_reset_n = hub_rst.pin(),
        },
        .{ .ready_timeout_ms = 10 },
    );

    try std.testing.expectError(error.UnexpectedMagic, xu.enterUsbDacMode());
    try std.testing.expectEqual(BridgeMode.off, xu.mode);
    try std.testing.expect(!core_en.level);
    try std.testing.expect(hub_rst.level);

    dev.regs[reg.magic] = expected_magic;
    dev.regs[reg.status] = 0x00; // Ready never sets.
    try std.testing.expectError(error.ReadyTimeout, xu.enterUsbDacMode());
    try std.testing.expect(!core_en.level);
    try std.testing.expect(hub_rst.level);

    dev.regs[reg.status] = reg.status_fault_bit;
    try std.testing.expectError(error.HardwareFault, xu.enterUsbDacMode());
    try std.testing.expect(!core_en.level);
    try std.testing.expect(hub_rst.level);
}

test "XU316 protocol mismatch, off-state guards, bad format register, mid-negotiation fault, and IRQ" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.regs[reg.magic] = expected_magic;
    dev.regs[reg.protocol_ver] = 0x99;

    var core_en = mock.MockGpioPin{};
    var reset_n = mock.MockGpioPin{};
    var clk_sel = mock.MockGpioPin{};
    var hub_rst = mock.MockGpioPin{};
    var int_n = mock.MockGpioPin{ .level = true };

    var xu = try Xu316Usb.init(
        i2c.i2cBus(),
        clk.clock(),
        .{
            .core_en = core_en.pin(),
            .reset_n = reset_n.pin(),
            .clk_sel = clk_sel.pin(),
            .hub_reset_n = hub_rst.pin(),
            .int_n = int_n.pin(),
        },
        .{},
    );

    try std.testing.expectError(error.InvalidState, xu.readStatus());
    try std.testing.expectError(error.InvalidState, xu.negotiateClockAndFormat());
    try std.testing.expect(!(try xu.isInterruptAsserted()));
    int_n.level = false;
    try std.testing.expect(try xu.isInterruptAsserted());

    try std.testing.expectError(error.UnsupportedProtocol, xu.enterUsbDacMode());
    try std.testing.expect(!core_en.level);
    try std.testing.expect(hub_rst.level);

    dev.regs[reg.protocol_ver] = expected_protocol_ver;
    dev.regs[reg.status] = reg.status_ready_bit;
    try xu.enterUsbDacMode();

    // Unknown register enum byte rejected as InvalidFormat.
    dev.regs[reg.audio_format] = 0xFE;
    dev.regs[reg.sample_rate] = @backingInt(Uac2Rate.pcm_48k);
    try std.testing.expectError(error.InvalidFormat, xu.readStatus());

    // Fault flag during negotiateClockAndFormat latches BridgeMode.fault.
    dev.regs[reg.audio_format] = @backingInt(Uac2Format.pcm_24);
    dev.regs[reg.status] = reg.status_ready_bit | reg.status_fault_bit;
    try std.testing.expectError(error.HardwareFault, xu.negotiateClockAndFormat());
    try std.testing.expectEqual(BridgeMode.fault, xu.mode);
}
