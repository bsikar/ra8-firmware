//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding, zero-heap NXP PCF85063A / PCF85063TP external I2C real-time clock driver.
//!
//! Features:
//!   - Burst BCD calendar date/time read and write (`0x04..0x0A`) with leap-year validation
//!   - Oscillator-stop (`OS`, bit 7 of Seconds) integrity detection and validation
//!   - Alarm configuration (`0x0B..0x0F`) and interrupt/flag management (`Control_2`)
//!   - Countdown timer (`0x10..0x11`) configuration and flag management
//!   - `CLKOUT` frequency control (`32768 Hz .. 1 Hz` / off), crystal load-cap select,
//!     signed 7-bit frequency offset trim (`0x02`), soft reset (`0x58`), and RAM byte (`0x03`)

const std = @import("std");
const bus = @import("bus.zig");

/// Default 7-bit I2C address of the NXP PCF85063 family.
pub const default_addr: u7 = 0x51;

/// PCF85063 register addresses.
pub const Reg = struct {
    pub const control_1: u8 = 0x00;
    pub const control_2: u8 = 0x01;
    pub const offset: u8 = 0x02;
    pub const ram_byte: u8 = 0x03;
    pub const seconds: u8 = 0x04;
    pub const minutes: u8 = 0x05;
    pub const hours: u8 = 0x06;
    pub const days: u8 = 0x07;
    pub const weekdays: u8 = 0x08;
    pub const months: u8 = 0x09;
    pub const years: u8 = 0x0A;
    pub const second_alarm: u8 = 0x0B;
    pub const minute_alarm: u8 = 0x0C;
    pub const hour_alarm: u8 = 0x0D;
    pub const day_alarm: u8 = 0x0E;
    pub const weekday_alarm: u8 = 0x0F;
    pub const timer_value: u8 = 0x10;
    pub const timer_mode: u8 = 0x11;
};

/// `Control_1` (0x00) bit masks and soft-reset command.
pub const Control1 = struct {
    pub const cap_sel: u8 = 1 << 0; // 0 = 7 pF, 1 = 12.5 pF
    pub const hour_12: u8 = 1 << 1; // 0 = 24-hour, 1 = 12-hour
    pub const cie: u8 = 1 << 2; // Correction interrupt enable
    pub const sr: u8 = 1 << 4; // Software reset
    pub const stop: u8 = 1 << 5; // 1 = RTC clock stopped
    pub const ext_test: u8 = 1 << 7; // External clock test mode
    pub const soft_reset_cmd: u8 = 0x58;
};

/// `Control_2` (0x01) bit masks.
pub const Control2 = struct {
    pub const cof_mask: u8 = 0x07; // CLKOUT frequency bits [2:0]
    pub const tf: u8 = 1 << 3; // Timer flag (write 0 to clear)
    pub const hmi: u8 = 1 << 4; // Half-minute interrupt enable
    pub const mi: u8 = 1 << 5; // Minute interrupt enable
    pub const af: u8 = 1 << 6; // Alarm flag (write 0 to clear)
    pub const aie: u8 = 1 << 7; // Alarm interrupt enable
};

/// `Seconds` (0x04) and Alarm register flags.
pub const SecondsBits = struct {
    pub const os_flag: u8 = 1 << 7; // Oscillator stopped integrity flag
    pub const bcd_mask: u8 = 0x7F;
};

pub const AlarmBits = struct {
    pub const disabled: u8 = 1 << 7; // AEN_* = 1 disables field comparison
};

/// `Timer_mode` (0x11) bit masks.
pub const TimerModeBits = struct {
    pub const ti_tp: u8 = 1 << 0; // 0 = permanent INT, 1 = pulsed INT
    pub const tie: u8 = 1 << 1; // Timer interrupt enable
    pub const te: u8 = 1 << 2; // Timer enable
    pub const tcf_shift: u3 = 3; // Timer clock frequency bits [4:3]
};

/// Crystal internal load capacitance (`Control_1.CAP_SEL`).
pub const LoadCap = enum(u1) {
    pf7 = 0,
    pf12_5 = 1,
};

/// `CLKOUT` pin output frequency (`Control_2.COF[2:0]`).
pub const ClkoutFreq = enum(u3) {
    hz32768 = 0b000,
    hz16384 = 0b001,
    hz8192 = 0b010,
    hz4096 = 0b011,
    hz2048 = 0b100,
    hz1024 = 0b101,
    hz1 = 0b110,
    off = 0b111,
};

/// Oscillator frequency offset correction interval (`Offset.MODE`).
pub const OffsetMode = enum(u1) {
    /// Normal mode: correction every 2 hours (4.34 ppm per LSB).
    normal_2h = 0,
    /// Course mode: correction every 4 minutes (4.069 ppm per LSB).
    course_4m = 1,
};

/// Countdown timer source clock (`Timer_mode.TCF[1:0]`).
pub const TimerClock = enum(u2) {
    hz4096 = 0b00,
    hz64 = 0b01,
    hz1 = 0b10,
    per_minute = 0b11,
};

pub const Error = bus.BusError || error{
    InvalidBcd,
    InvalidDateTime,
    InvalidAlarm,
    OscillatorStopped,
};

/// Calendar date and time in 24-hour format (`2000..2099`).
pub const DateTime = struct {
    year: u16, // 2000..2099
    month: u8, // 1..12
    day: u8, // 1..31
    weekday: u8 = 0, // 0..6 (0=Sunday .. 6=Saturday)
    hour: u8, // 0..23
    minute: u8, // 0..59
    second: u8, // 0..59

    pub fn isLeapYear(year: u16) bool {
        return (year % 4 == 0 and year % 100 != 0) or (year % 400 == 0);
    }

    pub fn daysInMonth(year: u16, month: u8) u8 {
        return switch (month) {
            1, 3, 5, 7, 8, 10, 12 => 31,
            4, 6, 9, 11 => 30,
            2 => if (isLeapYear(year)) 29 else 28,
            else => 0,
        };
    }

    pub fn validate(self: DateTime) Error!void {
        if (self.year < 2000 or self.year > 2099) return error.InvalidDateTime;
        if (self.month < 1 or self.month > 12) return error.InvalidDateTime;
        const max_day = daysInMonth(self.year, self.month);
        if (self.day < 1 or self.day > max_day) return error.InvalidDateTime;
        if (self.weekday > 6) return error.InvalidDateTime;
        if (self.hour > 23 or self.minute > 59 or self.second > 59) return error.InvalidDateTime;
    }
};

/// Result of reading the PCF85063 calendar registers alongside the `OS` integrity flag.
pub const ReadResult = struct {
    dt: DateTime,
    /// True if oscillator stop (`OS` bit) was set, indicating clock integrity was lost.
    oscillator_stopped: bool,
};

/// Alarm match specification (`null` fields are disabled via `AEN_* = 1`).
pub const Alarm = struct {
    second: ?u8 = null,
    minute: ?u8 = null,
    hour: ?u8 = null,
    day: ?u8 = null,
    weekday: ?u8 = null,

    pub fn validate(self: Alarm) Error!void {
        if (self.second) |s| if (s > 59) return error.InvalidAlarm;
        if (self.minute) |m| if (m > 59) return error.InvalidAlarm;
        if (self.hour) |h| if (h > 23) return error.InvalidAlarm;
        if (self.day) |d| if (d < 1 or d > 31) return error.InvalidAlarm;
        if (self.weekday) |w| if (w > 6) return error.InvalidAlarm;
    }
};

/// Countdown timer configuration.
pub const TimerConfig = struct {
    value: u8 = 0,
    clock: TimerClock = .hz1,
    enable: bool = false,
    enable_irq: bool = false,
    pulsed_irq: bool = false,
};

/// Encode decimal value (`0..99`) to packed BCD.
pub fn toBcd(val: u8) Error!u8 {
    if (val > 99) return error.InvalidBcd;
    return ((val / 10) << 4) | (val % 10);
}

/// Decode packed BCD byte to decimal (`0..99`), rejecting invalid hex nibbles (`A..F`).
pub fn fromBcd(bcd: u8) Error!u8 {
    const hi = bcd >> 4;
    const lo = bcd & 0x0F;
    if (hi > 9 or lo > 9) return error.InvalidBcd;
    return hi * 10 + lo;
}

/// Stateless/lightweight PCF85063 I2C RTC driver.
pub const Pcf85063 = struct {
    i2c: bus.I2cBus,
    addr: u7 = default_addr,

    pub fn init(i2c: bus.I2cBus, addr: u7) Pcf85063 {
        return .{ .i2c = i2c, .addr = addr };
    }

    /// Issue software reset (`Control_1 <- 0x58`).
    pub fn softReset(self: *const Pcf85063) Error!void {
        try self.i2c.writeReg8(self.addr, Reg.control_1, Control1.soft_reset_cmd);
    }

    /// Configure crystal internal load capacitance (`7 pF` or `12.5 pF`).
    pub fn setLoadCap(self: *const Pcf85063, cap: LoadCap) Error!void {
        var c1 = try self.i2c.readReg8(self.addr, Reg.control_1);
        c1 &= ~Control1.cap_sel;
        if (cap == .pf12_5) c1 |= Control1.cap_sel;
        try self.i2c.writeReg8(self.addr, Reg.control_1, c1);
    }

    /// Start (`stopped = false`) or halt (`stopped = true`) the RTC timekeeping counter.
    pub fn setStopped(self: *const Pcf85063, stopped: bool) Error!void {
        var c1 = try self.i2c.readReg8(self.addr, Reg.control_1);
        if (stopped) {
            c1 |= Control1.stop;
        } else {
            c1 &= ~Control1.stop;
        }
        try self.i2c.writeReg8(self.addr, Reg.control_1, c1);
    }

    /// Check the oscillator-stop (`OS`, bit 7 of `Seconds`) integrity flag.
    pub fn isOscillatorStopped(self: *const Pcf85063) Error!bool {
        const sec = try self.i2c.readReg8(self.addr, Reg.seconds);
        return (sec & SecondsBits.os_flag) != 0;
    }

    /// Burst-read all 7 calendar registers (`0x04..0x0A`) and decode BCD date/time + `OS` flag.
    pub fn readDateTime(self: *const Pcf85063) Error!ReadResult {
        var raw: [7]u8 = undefined;
        try self.i2c.readBytes(self.addr, Reg.seconds, &raw);

        const os_set = (raw[0] & SecondsBits.os_flag) != 0;
        const dt = DateTime{
            .second = try fromBcd(raw[0] & SecondsBits.bcd_mask),
            .minute = try fromBcd(raw[1] & 0x7F),
            .hour = try fromBcd(raw[2] & 0x3F),
            .day = try fromBcd(raw[3] & 0x3F),
            .weekday = raw[4] & 0x07,
            .month = try fromBcd(raw[5] & 0x1F),
            .year = 2000 + @as(u16, try fromBcd(raw[6])),
        };
        try dt.validate();
        return .{
            .dt = dt,
            .oscillator_stopped = os_set,
        };
    }

    /// Read calendar date/time and fail with `error.OscillatorStopped` if `OS` bit is set.
    pub fn readValidDateTime(self: *const Pcf85063) Error!DateTime {
        const res = try self.readDateTime();
        if (res.oscillator_stopped) return error.OscillatorStopped;
        return res.dt;
    }

    /// Validate and burst-write 24-hour BCD date/time (`0x04..0x0A`), clearing the `OS` flag.
    pub fn writeDateTime(self: *const Pcf85063, dt: DateTime) Error!void {
        try dt.validate();
        const payload = [8]u8{
            Reg.seconds,
            try toBcd(dt.second), // bit 7 = 0 clears OS flag
            try toBcd(dt.minute),
            try toBcd(dt.hour),
            try toBcd(dt.day),
            dt.weekday & 0x07,
            try toBcd(dt.month),
            try toBcd(@intCast(dt.year - 2000)),
        };
        try self.i2c.write(self.addr, &payload);
    }

    /// Configure `CLKOUT` output frequency (`Control_2.COF[2:0]`) without clearing pending flags.
    pub fn setClkout(self: *const Pcf85063, freq: ClkoutFreq) Error!void {
        var c2 = try self.i2c.readReg8(self.addr, Reg.control_2);
        c2 = (c2 & ~Control2.cof_mask) | @as(u8, @backingInt(freq));
        try self.i2c.writeReg8(self.addr, Reg.control_2, c2);
    }

    /// Write oscillator frequency offset trim (`Offset` reg `0x02`, signed `-64..+63`).
    pub fn setOffset(self: *const Pcf85063, mode: OffsetMode, offset_val: i7) Error!void {
        const raw_u7: u7 = @bitCast(offset_val);
        const reg_val: u8 = (@as(u8, @backingInt(mode)) << 7) | @as(u8, raw_u7);
        try self.i2c.writeReg8(self.addr, Reg.offset, reg_val);
    }

    /// Program alarm match registers (`0x0B..0x0F`) and enable/disable `Control_2.AIE`.
    pub fn setAlarm(self: *const Pcf85063, alarm: Alarm, enable_irq: bool) Error!void {
        try alarm.validate();
        const payload = [6]u8{
            Reg.second_alarm,
            if (alarm.second) |s| try toBcd(s) else AlarmBits.disabled,
            if (alarm.minute) |m| try toBcd(m) else AlarmBits.disabled,
            if (alarm.hour) |h| try toBcd(h) else AlarmBits.disabled,
            if (alarm.day) |d| try toBcd(d) else AlarmBits.disabled,
            if (alarm.weekday) |w| (w & 0x07) else AlarmBits.disabled,
        };
        try self.i2c.write(self.addr, &payload);

        var c2 = try self.i2c.readReg8(self.addr, Reg.control_2);
        if (enable_irq) {
            c2 |= Control2.aie;
        } else {
            c2 &= ~Control2.aie;
        }
        try self.i2c.writeReg8(self.addr, Reg.control_2, c2);
    }

    /// Disable all alarm fields and clear `AIE` + `AF`.
    pub fn disableAlarm(self: *const Pcf85063) Error!void {
        const payload = [6]u8{
            Reg.second_alarm,
            AlarmBits.disabled,
            AlarmBits.disabled,
            AlarmBits.disabled,
            AlarmBits.disabled,
            AlarmBits.disabled,
        };
        try self.i2c.write(self.addr, &payload);
        var c2 = try self.i2c.readReg8(self.addr, Reg.control_2);
        c2 &= ~(Control2.aie | Control2.af);
        try self.i2c.writeReg8(self.addr, Reg.control_2, c2);
    }

    /// Return true if `Control_2.AF` (Alarm Flag) is asserted.
    pub fn isAlarmTriggered(self: *const Pcf85063) Error!bool {
        const c2 = try self.i2c.readReg8(self.addr, Reg.control_2);
        return (c2 & Control2.af) != 0;
    }

    /// Clear `Control_2.AF` while preserving `TF`, `COF`, and interrupt enables.
    pub fn clearAlarmFlag(self: *const Pcf85063) Error!void {
        var c2 = try self.i2c.readReg8(self.addr, Reg.control_2);
        c2 &= ~Control2.af;
        try self.i2c.writeReg8(self.addr, Reg.control_2, c2);
    }

    /// Configure the countdown timer (`Timer_value` `0x10` + `Timer_mode` `0x11`).
    pub fn configureTimer(self: *const Pcf85063, cfg: TimerConfig) Error!void {
        var mode: u8 = @as(u8, @backingInt(cfg.clock)) << TimerModeBits.tcf_shift;
        if (cfg.enable) mode |= TimerModeBits.te;
        if (cfg.enable_irq) mode |= TimerModeBits.tie;
        if (cfg.pulsed_irq) mode |= TimerModeBits.ti_tp;
        try self.i2c.write(self.addr, &.{ Reg.timer_value, cfg.value, mode });
    }

    /// Return true if `Control_2.TF` (Timer Flag) is asserted.
    pub fn isTimerFlagSet(self: *const Pcf85063) Error!bool {
        const c2 = try self.i2c.readReg8(self.addr, Reg.control_2);
        return (c2 & Control2.tf) != 0;
    }

    /// Clear `Control_2.TF` while preserving `AF`, `COF`, and interrupt enables.
    pub fn clearTimerFlag(self: *const Pcf85063) Error!void {
        var c2 = try self.i2c.readReg8(self.addr, Reg.control_2);
        c2 &= ~Control2.tf;
        try self.i2c.writeReg8(self.addr, Reg.control_2, c2);
    }

    /// Read the general-purpose battery-backed RAM byte (`0x03`).
    pub fn readRamByte(self: *const Pcf85063) Error!u8 {
        return try self.i2c.readReg8(self.addr, Reg.ram_byte);
    }

    /// Write the general-purpose battery-backed RAM byte (`0x03`).
    pub fn writeRamByte(self: *const Pcf85063, val: u8) Error!void {
        try self.i2c.writeReg8(self.addr, Reg.ram_byte, val);
    }
};

// ============================================================================
// Host Unit Tests (Mock I2C + BCD, OS Flag, Leap Years, Alarm, Timer, CLKOUT)
// ============================================================================

const MockPcf85063 = struct {
    regs: [18]u8 = @splat(0),
    soft_resets: u32 = 0,

    fn i2cWrite(ctx: *anyopaque, addr: u7, data: []const u8) bus.BusError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        if (addr != default_addr or data.len < 2) return error.Nack;
        const start = data[0];
        if (start == Reg.control_1 and data[1] == Control1.soft_reset_cmd) {
            self.regs = @splat(0);
            self.regs[Reg.seconds] = SecondsBits.os_flag;
            self.soft_resets += 1;
            return;
        }
        var i: usize = 1;
        while (i < data.len) : (i += 1) {
            const idx = start + (i - 1);
            if (idx >= self.regs.len) return error.InvalidLength;
            self.regs[idx] = data[i];
        }
    }

    fn i2cRead(_: *anyopaque, _: u7, _: []u8) bus.BusError!void {
        return error.Nack;
    }

    fn i2cWriteRead(ctx: *anyopaque, addr: u7, tx: []const u8, rx: []u8) bus.BusError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        if (addr != default_addr or tx.len != 1) return error.Nack;
        const start = tx[0];
        for (rx, 0..) |*slot, i| {
            const idx = start + i;
            if (idx >= self.regs.len) return error.InvalidLength;
            slot.* = self.regs[idx];
        }
    }

    fn i2c(self: *MockPcf85063) bus.I2cBus {
        return .{ .ctx = @ptrCast(self), .vtable = &.{ .write = i2cWrite, .read = i2cRead, .writeRead = i2cWriteRead } };
    }
};

test "PCF85063 BCD codec and leap-year validation handle valid and invalid boundaries" {
    try std.testing.expectEqual(@as(u8, 0x00), try toBcd(0));
    try std.testing.expectEqual(@as(u8, 0x59), try toBcd(59));
    try std.testing.expectEqual(@as(u8, 0x99), try toBcd(99));
    try std.testing.expectError(error.InvalidBcd, toBcd(100));

    try std.testing.expectEqual(@as(u8, 42), try fromBcd(0x42));
    try std.testing.expectError(error.InvalidBcd, fromBcd(0xA0));
    try std.testing.expectError(error.InvalidBcd, fromBcd(0x1F));

    // Leap year 2024 Feb 29 valid; non-leap 2026 Feb 29 invalid
    try (DateTime{ .year = 2024, .month = 2, .day = 29, .hour = 12, .minute = 0, .second = 0 }).validate();
    try std.testing.expectError(
        error.InvalidDateTime,
        (DateTime{ .year = 2026, .month = 2, .day = 29, .hour = 12, .minute = 0, .second = 0 }).validate(),
    );
}

test "PCF85063 writes/reads BCD calendar, detects OS flag, and clears OS on write" {
    var mock = MockPcf85063{};
    const rtc = Pcf85063.init(mock.i2c(), default_addr);

    // Soft reset sets OS flag
    try rtc.softReset();
    try std.testing.expectEqual(@as(u32, 1), mock.soft_resets);
    try std.testing.expect(try rtc.isOscillatorStopped());

    // Populate a valid date with OS still set -> readValidDateTime errors
    mock.regs[Reg.days] = 0x01;
    mock.regs[Reg.months] = 0x01;
    try std.testing.expectError(error.OscillatorStopped, rtc.readValidDateTime());

    // Write valid timestamp -> clears OS flag and reads back identically
    const target = DateTime{
        .year = 2026,
        .month = 11,
        .day = 27,
        .weekday = 5,
        .hour = 14,
        .minute = 35,
        .second = 49,
    };
    try rtc.writeDateTime(target);
    try std.testing.expect(!try rtc.isOscillatorStopped());

    const read_back = try rtc.readValidDateTime();
    try std.testing.expectEqual(target, read_back);
    try std.testing.expectEqual(@as(u8, 0x49), mock.regs[Reg.seconds]);
    try std.testing.expectEqual(@as(u8, 0x26), mock.regs[Reg.years]);
}

test "PCF85063 configures alarm, countdown timer, CLKOUT, offset trim, load cap, and RAM byte" {
    var mock = MockPcf85063{};
    const rtc = Pcf85063.init(mock.i2c(), default_addr);

    // Alarm at 07:30:00 (day/weekday disabled) with IRQ enabled
    try rtc.setAlarm(.{ .second = 0, .minute = 30, .hour = 7 }, true);
    try std.testing.expectEqual(@as(u8, 0x00), mock.regs[Reg.second_alarm]);
    try std.testing.expectEqual(@as(u8, 0x30), mock.regs[Reg.minute_alarm]);
    try std.testing.expectEqual(@as(u8, 0x07), mock.regs[Reg.hour_alarm]);
    try std.testing.expectEqual(AlarmBits.disabled, mock.regs[Reg.day_alarm]);
    try std.testing.expectEqual(AlarmBits.disabled, mock.regs[Reg.weekday_alarm]);
    try std.testing.expect((mock.regs[Reg.control_2] & Control2.aie) != 0);

    // Simulate alarm flag + timer flag both set; clearing AF must preserve TF
    mock.regs[Reg.control_2] |= Control2.af | Control2.tf;
    try std.testing.expect(try rtc.isAlarmTriggered());
    try std.testing.expect(try rtc.isTimerFlagSet());
    try rtc.clearAlarmFlag();
    try std.testing.expect(!try rtc.isAlarmTriggered());
    try std.testing.expect(try rtc.isTimerFlagSet());
    try rtc.clearTimerFlag();
    try std.testing.expect(!try rtc.isTimerFlagSet());

    // CLKOUT = 1024 Hz (0b101)
    try rtc.setClkout(.hz1024);
    try std.testing.expectEqual(@as(u8, 0b101), mock.regs[Reg.control_2] & Control2.cof_mask);

    // Countdown timer: 15 ticks @ 1 Hz, enabled with pulsed IRQ
    try rtc.configureTimer(.{
        .value = 15,
        .clock = .hz1,
        .enable = true,
        .enable_irq = true,
        .pulsed_irq = true,
    });
    try std.testing.expectEqual(@as(u8, 15), mock.regs[Reg.timer_value]);
    try std.testing.expectEqual(
        (@as(u8, @backingInt(TimerClock.hz1)) << TimerModeBits.tcf_shift) |
            TimerModeBits.te | TimerModeBits.tie | TimerModeBits.ti_tp,
        mock.regs[Reg.timer_mode],
    );

    // Negative offset trim (-5 in course 4-min mode)
    try rtc.setOffset(.course_4m, -5);
    try std.testing.expectEqual(@as(u8, 0x80 | @as(u8, @as(u7, @bitCast(@as(i7, -5))))), mock.regs[Reg.offset]);

    // Load cap + stop + RAM byte
    try rtc.setLoadCap(.pf12_5);
    try std.testing.expect((mock.regs[Reg.control_1] & Control1.cap_sel) != 0);
    try rtc.setStopped(true);
    try std.testing.expect((mock.regs[Reg.control_1] & Control1.stop) != 0);
    try rtc.writeRamByte(0xA5);
    try std.testing.expectEqual(@as(u8, 0xA5), try rtc.readRamByte());

    // Invalid alarm rejected
    try std.testing.expectError(error.InvalidAlarm, rtc.setAlarm(.{ .hour = 24 }, false));

    // Disable alarm clears AIE/AF and sets all AEN_* bits
    mock.regs[Reg.control_2] |= Control2.af;
    try rtc.disableAlarm();
    try std.testing.expectEqual(@as(u8, 0), mock.regs[Reg.control_2] & (Control2.aie | Control2.af));
    try std.testing.expectEqual(AlarmBits.disabled, mock.regs[Reg.second_alarm]);
    try std.testing.expectEqual(AlarmBits.disabled, mock.regs[Reg.hour_alarm]);
}

test "PCF85063 rejects corrupt wire BCD and validates 2000..2099 year bounds" {
    var mock = MockPcf85063{};
    const rtc = Pcf85063.init(mock.i2c(), default_addr);

    try std.testing.expectError(
        error.InvalidDateTime,
        rtc.writeDateTime(.{ .year = 1999, .month = 12, .day = 31, .hour = 23, .minute = 59, .second = 59 }),
    );
    try std.testing.expectError(
        error.InvalidDateTime,
        rtc.writeDateTime(.{ .year = 2100, .month = 1, .day = 1, .hour = 0, .minute = 0, .second = 0 }),
    );

    // Boundary years 2000 and 2099 round-trip cleanly
    const y2000 = DateTime{ .year = 2000, .month = 2, .day = 29, .weekday = 2, .hour = 0, .minute = 0, .second = 0 };
    try rtc.writeDateTime(y2000);
    try std.testing.expectEqual(y2000, try rtc.readValidDateTime());

    const y2099 = DateTime{ .year = 2099, .month = 12, .day = 31, .weekday = 4, .hour = 23, .minute = 59, .second = 59 };
    try rtc.writeDateTime(y2099);
    try std.testing.expectEqual(y2099, try rtc.readValidDateTime());

    // Corrupt BCD nibble in minutes register fails cleanly
    mock.regs[Reg.minutes] = 0x5A;
    try std.testing.expectError(error.InvalidBcd, rtc.readDateTime());
}
