//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dongwoon DW9807 10-bit voice-coil motor (VCM) autofocus lens driver for
//! Raspberry Pi Camera Module 3 (SC1223) on `IIC1_CAM` (`0x0C`).

const std = @import("std");
const bus_mod = @import("bus.zig");

pub const I2cBus = bus_mod.I2cBus;
pub const Clock = bus_mod.Clock;
pub const BusError = bus_mod.BusError;

/// Default 7-bit I2C address of DW9807 on `IIC1_CAM`.
pub const i2c_addr: u7 = 0x0C;
/// Maximum 10-bit DAC position code (`0..1023`).
pub const max_code: u16 = 1023;
/// Post-wakeup stabilization time before DAC moves (ms).
pub const wake_settle_ms: u32 = 2;

/// DW9807 register addresses.
pub const Reg = struct {
    pub const ctl: u8 = 0x02;
    pub const msb: u8 = 0x03;
    pub const lsb: u8 = 0x04;
    pub const status: u8 = 0x05;
    pub const mode: u8 = 0x06;
    pub const vcm_freq: u8 = 0x07;
};

/// Control register (`0x02`) bit masks.
pub const ctl_pd_bit: u8 = 0x01;
pub const ctl_ring_bit: u8 = 0x02;

/// Anti-ringing Smart Actuator Control (SAC) modes in `MODE[7:6]`.
pub const SacMode = enum(u2) {
    direct = 0,
    sac2 = 1,
    sac3 = 2,
    sac4 = 3,
};

/// DW9807 SAC / step-rate configuration.
pub const SacConfig = struct {
    sac_mode: SacMode = .sac3,
    ring_enable: bool = true,
    prescale_div2: bool = false,
    vcm_freq_div: u6 = 0x20,
};

/// Stateful DW9807 VCM driver handle (zero heap allocations).
pub const Dw9807 = struct {
    i2c: I2cBus,
    clock: Clock,
    addr: u7 = i2c_addr,
    powered_down: bool = true,
    position: u16 = 0,
    sac: SacConfig = .{},

    pub fn init(i2c: I2cBus, clock: Clock) Dw9807 {
        return .{ .i2c = i2c, .clock = clock };
    }

    /// Wake VCM from standby, configure anti-ringing SAC step rate, and settle.
    pub fn wake(self: *Dw9807, sac: SacConfig) BusError!void {
        const ctl: u8 = if (sac.ring_enable) ctl_ring_bit else 0x00;
        try self.i2c.writeReg8(self.addr, Reg.ctl, ctl);
        self.clock.delayMs(wake_settle_ms);
        self.powered_down = false;
        try self.configureSac(sac);
    }

    /// Program SAC mode, prescaler, and VCM step-period divider.
    pub fn configureSac(self: *Dw9807, sac: SacConfig) BusError!void {
        const mode_byte: u8 = (@as(u8, @backingInt(sac.sac_mode)) << 6) | @as(u8, @intFromBool(sac.prescale_div2));
        const ctl_byte: u8 = (if (self.powered_down) ctl_pd_bit else 0) | (if (sac.ring_enable) ctl_ring_bit else 0);
        try self.i2c.writeReg8(self.addr, Reg.ctl, ctl_byte);
        try self.i2c.writeReg8(self.addr, Reg.mode, mode_byte);
        try self.i2c.writeReg8(self.addr, Reg.vcm_freq, sac.vcm_freq_div);
        self.sac = sac;
    }

    /// Clamp `code` to `0..1023` and write `MSB` + `LSB` in one atomic 3-byte I2C burst.
    pub fn setPosition(self: *Dw9807, code: u16) BusError!u16 {
        if (self.powered_down) {
            try self.wake(self.sac);
        }
        const clamped = clampCode(code);
        const msb: u8 = @intCast((clamped >> 8) & 0x03);
        const lsb: u8 = @intCast(clamped & 0xFF);
        try self.i2c.write(self.addr, &.{ Reg.msb, msb, lsb });
        self.position = clamped;
        return clamped;
    }

    /// Read back the current 10-bit DAC position from `MSB`/`LSB`.
    pub fn readPosition(self: *const Dw9807) BusError!u16 {
        const msb = try self.i2c.readReg8(self.addr, Reg.msb);
        const lsb = try self.i2c.readReg8(self.addr, Reg.lsb);
        return (@as(u16, msb & 0x03) << 8) | lsb;
    }

    /// Move monotonically toward `target` by at most `max_step` DAC codes.
    pub fn stepToward(self: *Dw9807, target: u16, max_step: u16) BusError!u16 {
        const goal = clampCode(target);
        const step = @max(@as(u16, 1), max_step);
        const next: u16 = if (goal > self.position)
            @min(goal, self.position +| step)
        else
            @max(goal, self.position -| step);
        return self.setPosition(next);
    }

    /// Enter low-power standby (`CTL.PD = 1`) after parking the lens softly at 0.
    pub fn powerDown(self: *Dw9807) BusError!void {
        if (!self.powered_down and self.position > 0) {
            _ = self.setPosition(0) catch {};
        }
        try self.i2c.writeReg8(self.addr, Reg.ctl, ctl_pd_bit);
        self.powered_down = true;
    }
};

/// Clamp any candidate DAC code into the valid 10-bit DW9807 range `0..1023`.
pub fn clampCode(code: u16) u16 {
    return @min(code, max_code);
}

test "Dw9807 clamps 10-bit DAC codes and writes MSB+LSB atomically" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var clk: bus_mod.MockClock = .{};
    var vcm = Dw9807.init(mock_i2c.bus(), clk.clock());

    try vcm.wake(.{ .sac_mode = .sac3, .ring_enable = true, .vcm_freq_div = 0x24 });
    try std.testing.expect(!vcm.powered_down);
    try std.testing.expectEqual(@as(u64, wake_settle_ms), clk.total_delayed_ms);
    try std.testing.expectEqual(@as(u8, 0x80), mock_i2c.getReg(i2c_addr, Reg.mode).?);
    try std.testing.expectEqual(@as(u8, 0x24), mock_i2c.getReg(i2c_addr, Reg.vcm_freq).?);

    const applied = try vcm.setPosition(1500);
    try std.testing.expectEqual(@as(u16, 1023), applied);
    try std.testing.expectEqual(@as(u16, 1023), try vcm.readPosition());

    const last = mock_i2c.log[mock_i2c.log_len - 1];
    try std.testing.expectEqual(@as(u8, 3), last.len);
    try std.testing.expectEqual(@as(u8, Reg.msb), last.bytes[0]);
    try std.testing.expectEqual(@as(u8, 0x03), last.bytes[1]);
    try std.testing.expectEqual(@as(u8, 0xFF), last.bytes[2]);
}

test "Dw9807 stepToward moves monotonically and powerDown sets PD bit" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var clk: bus_mod.MockClock = .{};
    var vcm = Dw9807.init(mock_i2c.bus(), clk.clock());
    try vcm.wake(.{});

    try std.testing.expectEqual(@as(u16, 100), try vcm.setPosition(100));
    try std.testing.expectEqual(@as(u16, 150), try vcm.stepToward(230, 50));
    try std.testing.expectEqual(@as(u16, 200), try vcm.stepToward(230, 50));
    try std.testing.expectEqual(@as(u16, 230), try vcm.stepToward(230, 50));
    try std.testing.expectEqual(@as(u16, 180), try vcm.stepToward(120, 50));

    try vcm.powerDown();
    try std.testing.expect(vcm.powered_down);
    try std.testing.expectEqual(@as(u8, ctl_pd_bit), mock_i2c.getReg(i2c_addr, Reg.ctl).?);
}
