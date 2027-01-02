//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Concrete zero-heap `ra8_hal` / `ra8_io` adapters implementing the canonical
//! freestanding driver bus traits (`fw_if.drv_bus`):
//! - `RiicI2cBus` (`ra8_i2c` / RIIC IIC0..2) & `I3cI2cBus` (`ra8_i3c` legacy I2C)
//! - `IoI2cBusAdapter` (existing `ra8_io.i2c_bus.Bus` -> `I2cBus`)
//! - `SpiBBus` (`ra8_spi` / SPI_B0..1) & `SciSpiBus` (`ra8_sci_spi` / SCI0..9)
//! - `SciUartBus` (`ra8_sci` polling TX/RX/flush)
//! - `GpioPinAdapter` (`ra8_gpio_write` atomic `PCNTR3` / `ra8_gpio_read`)
//! - `GptPwmOut` (`ra8_gpt_period_set` / `ra8_gpt_duty_cycle_set`)
//! - `SdhiBlockIoAdapter` & `BlockDeviceAdapter` (`ra8_sdcard_*` / `fw_if.BlockDevice` -> `BlockIo`)
//! - `MonotonicClock` (monotonic millisecond tick + delay)
//! - Re-exports `PowerGatedI2cBus` (isolator guard) and `FourCcI2cProxy` (4CC I2Cr/I2Cw).

const std = @import("std");
const fw_if = @import("fw_if");
const io_options = @import("io_options");
const io_err = @import("err.zig");
const io_hooks = @import("io_hooks.zig");
const io_types = @import("ra8_io_types.zig");

const has_platform = io_options.has_io_platform;

pub const drv_bus = fw_if.drv_bus;

pub const I2cBus = drv_bus.I2cBus;
pub const I2cError = drv_bus.I2cError;
pub const SpiBus = drv_bus.SpiBus;
pub const SpiError = drv_bus.SpiError;
pub const UartBus = drv_bus.UartBus;
pub const UartError = drv_bus.UartError;
pub const GpioPin = drv_bus.GpioPin;
pub const GpioLevel = drv_bus.GpioLevel;
pub const GpioError = drv_bus.GpioError;
pub const PwmOut = drv_bus.PwmOut;
pub const PwmError = drv_bus.PwmError;
pub const max_duty_bps = drv_bus.max_duty_bps;
pub const Clock = drv_bus.Clock;
pub const RegBus = drv_bus.RegBus;
pub const RegBusError = drv_bus.RegBusError;
pub const MmioRegBus = drv_bus.MmioRegBus;
pub const BlockIo = drv_bus.BlockIo;
pub const BlockIoError = drv_bus.BlockIoError;
pub const SECTOR_SIZE = drv_bus.SECTOR_SIZE;
pub const BlockDeviceBlockIo = drv_bus.BlockDeviceBlockIo;
pub const PowerGatedI2cBus = drv_bus.PowerGatedI2cBus;
pub const FourCcI2cProxy = drv_bus.FourCcI2cProxy;

// ---------------------------------------------------------------------------
// Injectable HAL Hooks (GPIO atomic PCNTR3, GPT PWM, SCI RX)
// ---------------------------------------------------------------------------

/// Direct HAL hook table for peripheral ops not already carried by `io_hooks.zig`.
/// Defaults bind directly to `ra8_hal.abi.*` in workspace/freestanding builds
/// (`io_options.has_io_platform == true`) and can be overridden in host tests.
pub const HalHooks = struct {
    sci_getc_polling: *const fn (u8, ?*u8) u16 = defaultSciGetc,
    gpio_write: *const fn (u16, u8) u16 = defaultGpioWrite,
    gpio_read: *const fn (u16, ?*u8) u16 = defaultGpioRead,
    gpt_period_set: *const fn (u8, u32) u16 = defaultGptPeriodSet,
    gpt_duty_cycle_set: *const fn (u8, u8, u32) u16 = defaultGptDutySet,

    fn defaultSciGetc(ch: u8, out_byte: ?*u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_sci_getc_polling(ch, out_byte);
        return io_err.not_supported;
    }

    fn defaultGpioWrite(pin: u16, level: u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_gpio_write(pin, level);
        return io_err.not_supported;
    }

    fn defaultGpioRead(pin: u16, out_level: ?*u8) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_gpio_read(pin, out_level);
        return io_err.not_supported;
    }

    fn defaultGptPeriodSet(ch: u8, period_counts: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_gpt_period_set(ch, period_counts);
        return io_err.not_supported;
    }

    fn defaultGptDutySet(ch: u8, pin: u8, compare_counts: u32) u16 {
        if (comptime has_platform) return @import("ra8_hal").abi.ra8_gpt_duty_cycle_set(ch, pin, compare_counts);
        return io_err.not_supported;
    }
};

pub var hal_hooks: HalHooks = .{};

pub fn resetHalHooks() void {
    hal_hooks = .{};
}

// ---------------------------------------------------------------------------
// Error Code Mappers (`u16` RA8 HAL/IO status -> canonical Zig error sets)
// ---------------------------------------------------------------------------

pub fn mapI2cErr(code: u16) I2cError!void {
    if (code == io_err.ok) return;
    return switch (code) {
        io_err.exists, io_err.not_found => error.Nack,
        io_err.busy, io_err.would_block => error.BusBusy,
        io_err.timeout => error.Timeout,
        io_err.invalid_arg, io_err.null_ptr => error.InvalidArg,
        io_err.invalid_size => error.InvalidLength,
        io_err.comm_error, io_err.protocol_error => error.BusError,
        io_err.not_initialized, io_err.access_denied => error.BusDisabled,
        else => error.IoError,
    };
}

pub fn mapSpiErr(code: u16) SpiError!void {
    if (code == io_err.ok) return;
    return switch (code) {
        io_err.busy, io_err.would_block => error.Busy,
        io_err.timeout => error.Timeout,
        io_err.no_mem => error.Overrun,
        io_err.invalid_arg, io_err.null_ptr => error.InvalidArg,
        io_err.invalid_size => error.InvalidLength,
        io_err.not_supported => error.NotSupported,
        else => error.IoError,
    };
}

pub fn mapUartErr(code: u16) UartError!void {
    if (code == io_err.ok) return;
    return switch (code) {
        io_err.timeout => error.Timeout,
        io_err.busy, io_err.would_block => error.Busy,
        io_err.no_mem => error.BufferFull,
        io_err.comm_error => error.Framing,
        io_err.protocol_error => error.Parity,
        io_err.not_initialized, io_err.invalid_state => error.NotReady,
        io_err.out_of_range => error.Overrun,
        else => error.IoError,
    };
}

pub fn mapGpioErr(code: u16) GpioError!void {
    if (code == io_err.ok) return;
    return switch (code) {
        io_err.not_supported => error.UnsupportedMode,
        io_err.not_initialized, io_err.access_denied => error.PinDisabled,
        io_err.hw_error => error.IoFault,
        else => error.IoError,
    };
}

pub fn mapPwmErr(code: u16) PwmError!void {
    if (code == io_err.ok) return;
    return switch (code) {
        io_err.not_initialized, io_err.access_denied => error.PwmDisabled,
        io_err.invalid_arg, io_err.out_of_range => error.InvalidFrequency,
        else => error.IoFault,
    };
}

pub fn mapBlockErr(code: u16) BlockIoError!void {
    if (code == io_err.ok) return;
    return switch (code) {
        io_err.timeout => error.Timeout,
        io_err.not_initialized, io_err.busy, io_err.invalid_state => error.NotReady,
        io_err.no_mem => error.BufferFull,
        io_err.not_found => error.MediaRemoved,
        io_err.out_of_range => error.OutOfRange,
        io_err.access_denied => error.WriteProtected,
        else => error.IoError,
    };
}

// ---------------------------------------------------------------------------
// RIIC & I3C I2C Bus Adapters
// ---------------------------------------------------------------------------

/// Concrete zero-heap adapter binding RA8 RIIC (`IIC0..IIC2`) to `drv_bus.I2cBus`.
pub const RiicI2cBus = struct {
    pub const channel_count: u8 = 3;

    channel: u8,

    pub fn init(channel: u8) I2cError!RiicI2cBus {
        if (channel >= channel_count) return error.InvalidArg;
        return .{ .channel = channel };
    }

    pub fn bus(self: *RiicI2cBus) I2cBus {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *RiicI2cBus) I2cBus {
        return self.bus();
    }

    const vtable: I2cBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .writeRead = writeReadImpl,
    };

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void {
        const self: *const RiicI2cBus = @ptrCast(@alignCast(ctx));
        if (data.len > std.math.maxInt(u32)) return error.InvalidLength;
        return mapI2cErr(io_hooks.i2c.write(self.channel, addr, data.ptr, @intCast(data.len), true));
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) I2cError!void {
        const self: *const RiicI2cBus = @ptrCast(@alignCast(ctx));
        if (buf.len > std.math.maxInt(u32)) return error.InvalidLength;
        return mapI2cErr(io_hooks.i2c.read(self.channel, addr, buf.ptr, @intCast(buf.len)));
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) I2cError!void {
        const self: *const RiicI2cBus = @ptrCast(@alignCast(ctx));
        if (write_data.len > std.math.maxInt(u32) or read_buf.len > std.math.maxInt(u32)) {
            return error.InvalidLength;
        }
        return mapI2cErr(io_hooks.i2c.transfer(
            self.channel,
            addr,
            write_data.ptr,
            @intCast(write_data.len),
            read_buf.ptr,
            @intCast(read_buf.len),
        ));
    }
};

/// Concrete zero-heap adapter binding RA8 I3C legacy-I2C mode (`I3C0`) to `drv_bus.I2cBus`.
pub const I3cI2cBus = struct {
    pub const channel_count: u8 = 1;

    channel: u8 = 0,

    pub fn init(channel: u8) I2cError!I3cI2cBus {
        if (channel >= channel_count) return error.InvalidArg;
        return .{ .channel = channel };
    }

    pub fn bus(self: *I3cI2cBus) I2cBus {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *I3cI2cBus) I2cBus {
        return self.bus();
    }

    const vtable: I2cBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .writeRead = writeReadImpl,
    };

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void {
        const self: *const I3cI2cBus = @ptrCast(@alignCast(ctx));
        if (data.len > std.math.maxInt(u32)) return error.InvalidLength;
        // `restart = false` terminates the transfer with STOP.
        return mapI2cErr(io_hooks.i3c.write(self.channel, addr, data.ptr, @intCast(data.len), false));
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) I2cError!void {
        const self: *const I3cI2cBus = @ptrCast(@alignCast(ctx));
        if (buf.len > std.math.maxInt(u32)) return error.InvalidLength;
        return mapI2cErr(io_hooks.i3c.read(self.channel, addr, buf.ptr, @intCast(buf.len), false));
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) I2cError!void {
        const self: *const I3cI2cBus = @ptrCast(@alignCast(ctx));
        if (write_data.len > std.math.maxInt(u32) or read_buf.len > std.math.maxInt(u32)) {
            return error.InvalidLength;
        }
        return mapI2cErr(io_hooks.i3c.transfer(
            self.channel,
            addr,
            write_data.ptr,
            @intCast(write_data.len),
            read_buf.ptr,
            @intCast(read_buf.len),
        ));
    }
};

/// Adapter wrapping an already-bound legacy `ra8_io_types.i2c.Bus` into `drv_bus.I2cBus`.
pub const IoI2cBusAdapter = struct {
    raw: io_types.i2c.Bus,

    pub fn init(raw: io_types.i2c.Bus) I2cError!IoI2cBusAdapter {
        if (raw.iface == null) return error.BusDisabled;
        return .{ .raw = raw };
    }

    pub fn bus(self: *IoI2cBusAdapter) I2cBus {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *IoI2cBusAdapter) I2cBus {
        return self.bus();
    }

    const vtable: I2cBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .writeRead = writeReadImpl,
    };

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void {
        const self: *const IoI2cBusAdapter = @ptrCast(@alignCast(ctx));
        const vt = self.raw.iface orelse return error.BusDisabled;
        const op = vt.write orelse return error.BusDisabled;
        if (data.len > std.math.maxInt(u32)) return error.InvalidLength;
        return mapI2cErr(op(self.raw.ctx, addr, data.ptr, @intCast(data.len), true));
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) I2cError!void {
        const self: *const IoI2cBusAdapter = @ptrCast(@alignCast(ctx));
        const vt = self.raw.iface orelse return error.BusDisabled;
        const op = vt.read orelse return error.BusDisabled;
        if (buf.len > std.math.maxInt(u32)) return error.InvalidLength;
        return mapI2cErr(op(self.raw.ctx, addr, buf.ptr, @intCast(buf.len)));
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) I2cError!void {
        const self: *const IoI2cBusAdapter = @ptrCast(@alignCast(ctx));
        const vt = self.raw.iface orelse return error.BusDisabled;
        const op = vt.transfer orelse return error.BusDisabled;
        if (write_data.len > std.math.maxInt(u32) or read_buf.len > std.math.maxInt(u32)) {
            return error.InvalidLength;
        }
        return mapI2cErr(op(
            self.raw.ctx,
            addr,
            write_data.ptr,
            @intCast(write_data.len),
            read_buf.ptr,
            @intCast(read_buf.len),
        ));
    }
};

// ---------------------------------------------------------------------------
// SPI_B & SCI_SPI Bus Adapters
// ---------------------------------------------------------------------------

/// Concrete zero-heap adapter binding RA8 SPI_B (`SPI0..SPI1`) to `drv_bus.SpiBus`.
pub const SpiBBus = struct {
    pub const channel_count: u8 = 2;
    pub const width_8: u8 = 7;

    channel: u8,
    bit_width: u8 = width_8,

    pub fn init(channel: u8) SpiError!SpiBBus {
        if (channel >= channel_count) return error.InvalidArg;
        return .{ .channel = channel };
    }

    pub fn bus(self: *SpiBBus) SpiBus {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *SpiBBus) SpiBus {
        return self.bus();
    }

    const vtable: SpiBus.VTable = .{
        .transfer = transferImpl,
        .setClockHz = setClockImpl,
    };

    fn transferImpl(ctx: *anyopaque, tx: ?[]const u8, rx: ?[]u8) SpiError!void {
        const self: *const SpiBBus = @ptrCast(@alignCast(ctx));
        const len = if (tx) |t| t.len else rx.?.len;
        if (len > std.math.maxInt(u32)) return error.InvalidLength;
        if (len == 1 and self.bit_width == width_8) {
            const tx_byte: u8 = if (tx) |t| t[0] else 0xFF;
            const rx_ptr: ?*u8 = if (rx) |r| &r[0] else null;
            return mapSpiErr(io_hooks.spi_b.xfer8(self.channel, tx_byte, rx_ptr));
        }
        return mapSpiErr(io_hooks.spi_b.write_read(
            self.channel,
            if (tx) |t| @ptrCast(t.ptr) else null,
            if (rx) |r| @ptrCast(r.ptr) else null,
            @intCast(len),
            self.bit_width,
        ));
    }

    fn setClockImpl(ctx: *anyopaque, baud_hz: u32, pclk_hz: u32) SpiError!void {
        const self: *const SpiBBus = @ptrCast(@alignCast(ctx));
        return mapSpiErr(io_hooks.spi_b.set_clock(self.channel, baud_hz, pclk_hz));
    }
};

/// Concrete zero-heap adapter binding RA8 SCI_B Simple SPI (`SCI0..SCI9`) to `drv_bus.SpiBus`.
pub const SciSpiBus = struct {
    pub const channel_count: u8 = 10;

    channel: u8,

    pub fn init(channel: u8) SpiError!SciSpiBus {
        if (channel >= channel_count) return error.InvalidArg;
        return .{ .channel = channel };
    }

    pub fn bus(self: *SciSpiBus) SpiBus {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *SciSpiBus) SpiBus {
        return self.bus();
    }

    const vtable: SpiBus.VTable = .{
        .transfer = transferImpl,
        .setClockHz = setClockImpl,
    };

    fn transferImpl(ctx: *anyopaque, tx: ?[]const u8, rx: ?[]u8) SpiError!void {
        const self: *const SciSpiBus = @ptrCast(@alignCast(ctx));
        const len = if (tx) |t| t.len else rx.?.len;
        if (len > std.math.maxInt(u32)) return error.InvalidLength;
        if (len == 1) {
            const tx_byte: u8 = if (tx) |t| t[0] else 0xFF;
            const rx_ptr: ?*u8 = if (rx) |r| &r[0] else null;
            return mapSpiErr(io_hooks.sci_spi.xfer8(self.channel, tx_byte, rx_ptr));
        }
        return mapSpiErr(io_hooks.sci_spi.xfer(
            self.channel,
            if (tx) |t| t.ptr else null,
            if (rx) |r| r.ptr else null,
            @intCast(len),
        ));
    }

    fn setClockImpl(ctx: *anyopaque, baud_hz: u32, pclk_hz: u32) SpiError!void {
        const self: *const SciSpiBus = @ptrCast(@alignCast(ctx));
        return mapSpiErr(io_hooks.sci_spi.set_clock(self.channel, baud_hz, pclk_hz));
    }
};

// ---------------------------------------------------------------------------
// SCI_B UART Bus Adapter
// ---------------------------------------------------------------------------

/// Concrete zero-heap adapter binding RA8 SCI_B UART (`SCI0..SCI9`) to `drv_bus.UartBus`.
pub const SciUartBus = struct {
    pub const channel_count: u8 = 10;

    channel: u8,

    pub fn init(channel: u8) UartError!SciUartBus {
        if (channel >= channel_count) return error.NotReady;
        return .{ .channel = channel };
    }

    pub fn bus(self: *SciUartBus) UartBus {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *SciUartBus) UartBus {
        return self.bus();
    }

    const vtable: UartBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .flush = flushImpl,
    };

    fn writeImpl(ctx: *anyopaque, data: []const u8) UartError!usize {
        const self: *const SciUartBus = @ptrCast(@alignCast(ctx));
        if (data.len == 0) return 0;
        if (data.len > std.math.maxInt(u32)) return error.BufferFull;
        try mapUartErr(io_hooks.uart.write_polling(self.channel, data.ptr, @intCast(data.len)));
        return data.len;
    }

    fn readImpl(ctx: *anyopaque, out: []u8) UartError!usize {
        const self: *const SciUartBus = @ptrCast(@alignCast(ctx));
        var count: usize = 0;
        while (count < out.len) {
            var byte: u8 = 0;
            const rc = hal_hooks.sci_getc_polling(self.channel, &byte);
            if (rc == io_err.ok) {
                out[count] = byte;
                count += 1;
                continue;
            }
            if (rc == io_err.timeout or rc == io_err.no_data or rc == io_err.would_block) {
                return count;
            }
            if (count > 0) return count;
            try mapUartErr(rc);
        }
        return count;
    }

    fn flushImpl(ctx: *anyopaque) UartError!void {
        const self: *const SciUartBus = @ptrCast(@alignCast(ctx));
        return mapUartErr(io_hooks.uart.flush(self.channel));
    }
};

// ---------------------------------------------------------------------------
// GPIO Pin Adapter (atomic PCNTR3 via `ra8_gpio_write` / `ra8_gpio_read`)
// ---------------------------------------------------------------------------

/// Concrete zero-heap adapter binding an RA8 GPIO pin (`(port << 8) | bit`)
/// through `ra8_hal`'s atomic `PCNTR3` write and `PCNTR2` read to `drv_bus.GpioPin`.
pub const GpioPinAdapter = struct {
    pin: u16,
    active_low: bool = false,

    /// Encode RA8 `(port, bit)` pair to HAL `u16` pin identifier.
    pub fn encodePin(port: u8, bit: u8) u16 {
        return (@as(u16, port) << 8) | @as(u16, bit);
    }

    pub fn init(pin: u16) GpioPinAdapter {
        return .{ .pin = pin };
    }

    pub fn initPortBit(port: u8, bit: u8) GpioPinAdapter {
        return .{ .pin = encodePin(port, bit) };
    }

    pub fn initActiveLow(pin: u16) GpioPinAdapter {
        return .{ .pin = pin, .active_low = true };
    }

    pub fn gpioPin(self: *GpioPinAdapter) GpioPin {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *GpioPinAdapter) GpioPin {
        return self.gpioPin();
    }

    const vtable: GpioPin.VTable = .{
        .read = readImpl,
        .write = writeImpl,
    };

    fn readImpl(ctx: *anyopaque) GpioError!GpioLevel {
        const self: *const GpioPinAdapter = @ptrCast(@alignCast(ctx));
        var raw: u8 = 0;
        try mapGpioErr(hal_hooks.gpio_read(self.pin, &raw));
        const high = (raw != 0);
        return GpioLevel.fromBool(if (self.active_low) !high else high);
    }

    fn writeImpl(ctx: *anyopaque, level: GpioLevel) GpioError!void {
        const self: *const GpioPinAdapter = @ptrCast(@alignCast(ctx));
        const phys_high = if (self.active_low) level == .low else level == .high;
        return mapGpioErr(hal_hooks.gpio_write(self.pin, if (phys_high) 1 else 0));
    }
};

// ---------------------------------------------------------------------------
// GPT PWM Adapter
// ---------------------------------------------------------------------------

/// Concrete zero-heap adapter binding an RA8 GPT channel + pin (`GTIOCA=0` /
/// `GTIOCB=1`) to `drv_bus.PwmOut` using basis-point duty cycles (`0..10_000`).
pub const GptPwmOut = struct {
    channel: u8,
    /// GPT output pin: `0 = GTIOCA`, `1 = GTIOCB`.
    pin: u8 = 0,
    pclk_hz: u32,
    freq_hz: u32 = 20_000,
    period_counts: u32 = 0,
    duty_bps: u16 = 0,
    active_low: bool = false,

    pub fn init(channel: u8, pin: u8, pclk_hz: u32, initial_freq_hz: u32) PwmError!GptPwmOut {
        if (pin > 1 or pclk_hz == 0 or initial_freq_hz == 0) return error.InvalidFrequency;
        const period = pclk_hz / initial_freq_hz;
        if (period == 0) return error.InvalidFrequency;
        return .{
            .channel = channel,
            .pin = pin,
            .pclk_hz = pclk_hz,
            .freq_hz = initial_freq_hz,
            .period_counts = period,
        };
    }

    pub fn pwmOut(self: *GptPwmOut) PwmOut {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *GptPwmOut) PwmOut {
        return self.pwmOut();
    }

    const vtable: PwmOut.VTable = .{
        .setFrequencyHz = setFreqImpl,
        .setDutyBps = setDutyImpl,
    };

    fn computeCompare(self: *const GptPwmOut, duty_bps: u16) u32 {
        const effective: u64 = if (self.active_low) max_duty_bps - duty_bps else duty_bps;
        return @intCast((@as(u64, self.period_counts) * effective) / max_duty_bps);
    }

    fn setFreqImpl(ctx: *anyopaque, freq_hz: u32) PwmError!void {
        const self: *GptPwmOut = @ptrCast(@alignCast(ctx));
        if (freq_hz == 0 or self.pclk_hz == 0) return error.InvalidFrequency;
        const period = self.pclk_hz / freq_hz;
        if (period == 0) return error.InvalidFrequency;
        try mapPwmErr(hal_hooks.gpt_period_set(self.channel, period));
        self.freq_hz = freq_hz;
        self.period_counts = period;
        const cmp = self.computeCompare(self.duty_bps);
        try mapPwmErr(hal_hooks.gpt_duty_cycle_set(self.channel, self.pin, cmp));
    }

    fn setDutyImpl(ctx: *anyopaque, duty_bps: u16) PwmError!void {
        const self: *GptPwmOut = @ptrCast(@alignCast(ctx));
        if (duty_bps > max_duty_bps) return error.InvalidDuty;
        if (self.period_counts == 0) return error.PwmDisabled;
        const cmp = self.computeCompare(duty_bps);
        try mapPwmErr(hal_hooks.gpt_duty_cycle_set(self.channel, self.pin, cmp));
        self.duty_bps = duty_bps;
    }
};

// ---------------------------------------------------------------------------
// SDHI & BlockDevice Adapters -> `drv_bus.BlockIo`
// ---------------------------------------------------------------------------

/// Concrete zero-heap adapter binding RA8 SDHI (`ra8_sdcard_*` via `io_hooks.sdhi`)
/// directly to `drv_bus.BlockIo` with optional card-detect / write-protect GPIOs.
pub const SdhiBlockIoAdapter = struct {
    card_detect: ?GpioPin = null,
    card_detect_active_low: bool = true,
    write_protect: ?GpioPin = null,
    write_protect_active_high: bool = true,

    pub fn blockIo(self: *SdhiBlockIoAdapter) BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = isCardInsertedImpl,
            .isWriteProtected = isWriteProtectedImpl,
            .readCidCsd = readCidCsdImpl,
            .readSector = readSectorImpl,
            .writeSector = writeSectorImpl,
            .syncHardware = null,
        };
    }

    fn isCardInsertedImpl(raw: *anyopaque) bool {
        const self: *const SdhiBlockIoAdapter = @ptrCast(@alignCast(raw));
        if (self.card_detect) |pin| {
            const high = pin.isHigh() catch return false;
            return if (self.card_detect_active_low) !high else high;
        }
        var blocks: u32 = 0;
        return io_hooks.sdhi.get_capacity(&blocks) == io_err.ok and blocks > 0;
    }

    fn isWriteProtectedImpl(raw: *anyopaque) bool {
        const self: *const SdhiBlockIoAdapter = @ptrCast(@alignCast(raw));
        if (self.write_protect) |pin| {
            const high = pin.isHigh() catch return true;
            return if (self.write_protect_active_high) high else !high;
        }
        return false;
    }

    fn readCidCsdImpl(raw: *anyopaque, cid_out: *[16]u8, csd_out: *[16]u8) BlockIoError!void {
        if (!isCardInsertedImpl(raw)) return error.MediaRemoved;
        var blocks: u32 = 0;
        try mapBlockErr(io_hooks.sdhi.get_capacity(&blocks));
        if (blocks == 0) return error.NotReady;

        cid_out.* = .{
            0x03, 'R',  'A',  'S',  'D',  'H',  'I',  '0',
            0x10, 0x00, 0x00, 0x00, 0x01, 0x01, 0xA1, 0x01,
        };

        const units: u32 = if (blocks >= 1024) (blocks / 1024) - 1 else 0;
        const c_size: u22 = @intCast(@min(units, std.math.maxInt(u22)));
        @memset(csd_out, 0);
        csd_out[0] = 0x40;
        csd_out[3] = 0x32;
        csd_out[7] = @intCast((c_size >> 16) & 0x3F);
        csd_out[8] = @intCast((c_size >> 8) & 0xFF);
        csd_out[9] = @intCast(c_size & 0xFF);
        if (isWriteProtectedImpl(raw)) csd_out[14] |= 0x10;
    }

    fn readSectorImpl(raw: *anyopaque, lba: u32, out: *[SECTOR_SIZE]u8) BlockIoError!void {
        if (!isCardInsertedImpl(raw)) return error.MediaRemoved;
        return mapBlockErr(io_hooks.sdhi.read_blocks(lba, out, 1));
    }

    fn writeSectorImpl(raw: *anyopaque, lba: u32, data: *const [SECTOR_SIZE]u8) BlockIoError!void {
        if (!isCardInsertedImpl(raw)) return error.MediaRemoved;
        if (isWriteProtectedImpl(raw)) return error.WriteProtected;
        return mapBlockErr(io_hooks.sdhi.write_blocks(lba, data, 1));
    }
};

/// Build a `BlockDeviceBlockIo` adapter directly from a `fw_if.BlockDevice`.
pub fn fromBlockDevice(bd: fw_if.BlockDevice) BlockDeviceBlockIo {
    return BlockDeviceBlockIo.init(bd);
}

/// Build a `BlockDeviceBlockIo` adapter from a legacy C-ABI `fw_if.blockdev.Device`.
pub fn fromAbiBlockDevice(dev: *const fw_if.blockdev.Device) fw_if.Error!BlockDeviceBlockIo {
    const bd = try fw_if.BlockDevice.fromAbi(dev);
    return BlockDeviceBlockIo.init(bd);
}

// ---------------------------------------------------------------------------
// Monotonic Clock Adapter
// ---------------------------------------------------------------------------

/// Concrete zero-heap adapter binding a platform monotonic millisecond counter
/// (e.g. SysTick / AGT / RTOS tick) and optional delay hook to `drv_bus.Clock`.
pub const MonotonicClock = struct {
    now_ms_fn: *const fn () u64,
    delay_ms_fn: ?*const fn (u32) void = null,

    pub fn init(now_ms_fn: *const fn () u64, delay_ms_fn: ?*const fn (u32) void) MonotonicClock {
        return .{
            .now_ms_fn = now_ms_fn,
            .delay_ms_fn = delay_ms_fn,
        };
    }

    pub fn clock(self: *MonotonicClock) Clock {
        return .{ .ctx = @ptrCast(self), .vtable = &vtable };
    }

    pub fn interface(self: *MonotonicClock) Clock {
        return self.clock();
    }

    const vtable: Clock.VTable = .{
        .nowMs = nowMsImpl,
        .delayMs = delayMsImpl,
    };

    fn nowMsImpl(ctx: *anyopaque) u64 {
        const self: *const MonotonicClock = @ptrCast(@alignCast(ctx));
        return self.now_ms_fn();
    }

    fn delayMsImpl(ctx: *anyopaque, ms: u32) void {
        const self: *const MonotonicClock = @ptrCast(@alignCast(ctx));
        if (self.delay_ms_fn) |f| {
            f(ms);
            return;
        }
        const start = self.now_ms_fn();
        while ((self.now_ms_fn() -% start) < ms) {
            std.atomic.spinLoopHint();
        }
    }
};

// ---------------------------------------------------------------------------
// Unit Tests
// ---------------------------------------------------------------------------

test "RiicI2cBus and I3cI2cBus map transfers and RA8 error codes accurately" {
    defer io_hooks.resetAll();

    const State = struct {
        var last_ch: u8 = 0xFF;
        var last_addr: u8 = 0;
        var last_restart: bool = true;
        var rc: u16 = io_err.ok;
        var regs: [256]u8 = @splat(0);

        fn i2cWrite(ch: u8, addr: u8, data: ?[*]const u8, len: u32, _: bool) u16 {
            last_ch = ch;
            last_addr = addr;
            if (rc != io_err.ok) return rc;
            const src = data.?[0..len];
            regs[src[0]] = src[1];
            return io_err.ok;
        }
        fn i2cRead(ch: u8, addr: u8, buf: ?[*]u8, len: u32) u16 {
            last_ch = ch;
            last_addr = addr;
            if (rc != io_err.ok) return rc;
            @memset(buf.?[0..len], 0x5A);
            return io_err.ok;
        }
        fn i2cTransfer(ch: u8, addr: u8, tx: ?[*]const u8, _: u32, rx: ?[*]u8, rx_len: u32) u16 {
            last_ch = ch;
            last_addr = addr;
            if (rc != io_err.ok) return rc;
            const reg = tx.?[0];
            for (0..rx_len) |i| rx.?[i] = regs[(reg + i) & 0xFF];
            return io_err.ok;
        }
        fn i3cWrite(ch: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) u16 {
            last_restart = restart;
            return i2cWrite(ch, addr, data, len, !restart);
        }
        fn i3cRead(ch: u8, addr: u8, buf: ?[*]u8, len: u32, restart: bool) u16 {
            last_restart = restart;
            return i2cRead(ch, addr, buf, len);
        }
    };

    State.rc = io_err.ok;
    io_hooks.i2c = .{ .write = State.i2cWrite, .read = State.i2cRead, .transfer = State.i2cTransfer };
    io_hooks.i3c = .{ .write = State.i3cWrite, .read = State.i3cRead, .transfer = State.i2cTransfer };

    try std.testing.expectError(error.InvalidArg, RiicI2cBus.init(3));
    try std.testing.expectError(error.InvalidArg, I3cI2cBus.init(1));

    var riic = try RiicI2cBus.init(1);
    const bus1 = riic.interface();
    try bus1.writeReg8(0x48, 0x12, 0xCD);
    try std.testing.expectEqual(@as(u8, 1), State.last_ch);
    try std.testing.expectEqual(@as(u8, 0x48), State.last_addr);
    try std.testing.expectEqual(@as(u8, 0xCD), try bus1.readReg8(0x48, 0x12));

    var i3c = try I3cI2cBus.init(0);
    const bus0 = i3c.interface();
    try bus0.writeReg8(0x24, 0x05, 0x77);
    try std.testing.expect(!State.last_restart);
    try std.testing.expectEqual(@as(u8, 0x77), try bus0.readReg8(0x24, 0x05));

    State.rc = io_err.exists;
    try std.testing.expectError(error.Nack, bus1.readReg8(0x48, 0x12));
    State.rc = io_err.timeout;
    try std.testing.expectError(error.Timeout, bus1.readReg8(0x48, 0x12));
    State.rc = io_err.busy;
    try std.testing.expectError(error.BusBusy, bus1.readReg8(0x48, 0x12));
    State.rc = io_err.comm_error;
    try std.testing.expectError(error.BusError, bus1.readReg8(0x48, 0x12));
}

test "PowerGatedI2cBus composed with RiicI2cBus and GpioPinAdapter blocks I2C when rail is off" {
    defer io_hooks.resetAll();
    defer resetHalHooks();

    const State = struct {
        var i2c_calls: u32 = 0;
        var pin_level: u8 = 0;

        fn i2cWrite(_: u8, _: u8, _: ?[*]const u8, _: u32, _: bool) u16 {
            i2c_calls += 1;
            return io_err.ok;
        }
        fn i2cRead(_: u8, _: u8, buf: ?[*]u8, len: u32) u16 {
            i2c_calls += 1;
            @memset(buf.?[0..len], 0x42);
            return io_err.ok;
        }
        fn i2cXfer(_: u8, _: u8, _: ?[*]const u8, _: u32, rx: ?[*]u8, rx_len: u32) u16 {
            i2c_calls += 1;
            @memset(rx.?[0..rx_len], 0x42);
            return io_err.ok;
        }
        fn gpioWrite(_: u16, level: u8) u16 {
            pin_level = level;
            return io_err.ok;
        }
        fn gpioRead(_: u16, out: ?*u8) u16 {
            out.?.* = pin_level;
            return io_err.ok;
        }
    };

    State.i2c_calls = 0;
    State.pin_level = 0;
    io_hooks.i2c = .{ .write = State.i2cWrite, .read = State.i2cRead, .transfer = State.i2cXfer };
    hal_hooks.gpio_write = State.gpioWrite;
    hal_hooks.gpio_read = State.gpioRead;

    var riic = try RiicI2cBus.init(0);
    var tp_pwr_en = GpioPinAdapter.initPortBit(4, 3);
    var guard = PowerGatedI2cBus.init(riic.interface(), tp_pwr_en.interface());
    const safe_i2c = guard.interface();

    // While TP_PWR_EN is low, I2C must be blocked before hitting RIIC.
    try std.testing.expectError(error.BusIsolated, safe_i2c.readReg8(0x24, 0x00));
    try std.testing.expectEqual(@as(u32, 0), State.i2c_calls);
    try std.testing.expectEqual(@as(u32, 1), guard.blocked_count);

    // Enable rail via atomic GPIO adapter -> I2C now reaches RIIC cleanly.
    try tp_pwr_en.interface().setHigh();
    try std.testing.expectEqual(@as(u8, 0x42), try safe_i2c.readReg8(0x24, 0x00));
    try std.testing.expectEqual(@as(u32, 1), State.i2c_calls);
}

test "SpiBBus, SciSpiBus, SciUartBus, GpioPinAdapter, GptPwmOut, SdhiBlockIoAdapter, and MonotonicClock" {
    defer io_hooks.resetAll();
    defer resetHalHooks();

    const State = struct {
        var spi_ch: u8 = 0xFF;
        var spi_baud: u32 = 0;
        var uart_tx: [16]u8 = @splat(0);
        var uart_tx_len: usize = 0;
        var uart_rx: [4]u8 = .{ 'O', 'K', '\r', '\n' };
        var uart_rx_pos: usize = 0;
        var uart_flushed: bool = false;
        var gpio_last_pin: u16 = 0;
        var gpio_val: u8 = 0;
        var gpt_period: u32 = 0;
        var gpt_duty: u32 = 0;
        var sd_sector: [SECTOR_SIZE]u8 = @splat(0);
        var ticks_ms: u64 = 1000;

        fn spiXfer8(ch: u8, tx: u8, rx: ?*u8) u16 {
            spi_ch = ch;
            if (rx) |r| r.* = tx ^ 0xFF;
            return io_err.ok;
        }
        fn spiWr(ch: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, _: u8) u16 {
            spi_ch = ch;
            if (rx) |rp| {
                const dst: [*]u8 = @ptrCast(rp);
                if (tx) |tp| {
                    const src: [*]const u8 = @ptrCast(tp);
                    for (0..len) |i| dst[i] = src[i] +% 1;
                } else {
                    @memset(dst[0..len], 0xEE);
                }
            }
            return io_err.ok;
        }
        fn sciSpiXfer(ch: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
            spi_ch = ch;
            if (rx) |dst| {
                for (0..len) |i| dst[i] = if (tx) |src| src[i] ^ 0xAA else 0x55;
            }
            return io_err.ok;
        }
        fn spiSetClk(ch: u8, baud: u32, _: u32) u16 {
            spi_ch = ch;
            spi_baud = baud;
            return io_err.ok;
        }
        fn uartWrite(_: u8, data: [*]const u8, len: u32) u16 {
            @memcpy(uart_tx[uart_tx_len .. uart_tx_len + len], data[0..len]);
            uart_tx_len += len;
            return io_err.ok;
        }
        fn uartFlush(_: u8) u16 {
            uart_flushed = true;
            return io_err.ok;
        }
        fn uartGetc(_: u8, out: ?*u8) u16 {
            if (uart_rx_pos >= uart_rx.len) return io_err.timeout;
            out.?.* = uart_rx[uart_rx_pos];
            uart_rx_pos += 1;
            return io_err.ok;
        }
        fn gpioWrite(pin: u16, lvl: u8) u16 {
            gpio_last_pin = pin;
            gpio_val = lvl;
            return io_err.ok;
        }
        fn gpioRead(pin: u16, out: ?*u8) u16 {
            gpio_last_pin = pin;
            out.?.* = gpio_val;
            return io_err.ok;
        }
        fn gptPeriod(_: u8, p: u32) u16 {
            gpt_period = p;
            return io_err.ok;
        }
        fn gptDuty(_: u8, _: u8, c: u32) u16 {
            gpt_duty = c;
            return io_err.ok;
        }
        fn sdRead(_: u32, buf: [*]u8, _: u32) u16 {
            @memcpy(buf[0..SECTOR_SIZE], &sd_sector);
            return io_err.ok;
        }
        fn sdWrite(_: u32, buf: [*]const u8, _: u32) u16 {
            @memcpy(&sd_sector, buf[0..SECTOR_SIZE]);
            return io_err.ok;
        }
        fn sdCap(out: *u32) u16 {
            out.* = 65536;
            return io_err.ok;
        }
        fn nowMs() u64 {
            return ticks_ms;
        }
        fn delayMs(ms: u32) void {
            ticks_ms += ms;
        }
    };

    io_hooks.spi_b = .{ .xfer8 = State.spiXfer8, .write_read = State.spiWr, .set_clock = State.spiSetClk };
    io_hooks.sci_spi = .{ .xfer8 = State.spiXfer8, .xfer = State.sciSpiXfer, .set_clock = State.spiSetClk };
    io_hooks.uart = .{ .write_polling = State.uartWrite, .flush = State.uartFlush };
    io_hooks.sdhi = .{ .read_blocks = State.sdRead, .write_blocks = State.sdWrite, .get_capacity = State.sdCap };
    hal_hooks = .{
        .sci_getc_polling = State.uartGetc,
        .gpio_write = State.gpioWrite,
        .gpio_read = State.gpioRead,
        .gpt_period_set = State.gptPeriod,
        .gpt_duty_cycle_set = State.gptDuty,
    };

    // SPI_B & SCI_SPI
    try std.testing.expectError(error.InvalidArg, SpiBBus.init(2));
    var spib = try SpiBBus.init(1);
    const spib_if = spib.interface();
    try std.testing.expectEqual(@as(u8, 0xA5), try spib_if.xfer8(0x5A));
    var rx2: [2]u8 = undefined;
    try spib_if.writeRead(&.{ 10, 20 }, &rx2);
    try std.testing.expectEqualSlices(u8, &.{ 11, 21 }, &rx2);
    try spib_if.setClockHz(24_000_000, 120_000_000);
    try std.testing.expectEqual(@as(u32, 24_000_000), State.spi_baud);

    var scispi = try SciSpiBus.init(3);
    try scispi.interface().writeRead(&.{ 0x0F, 0xF0 }, &rx2);
    try std.testing.expectEqualSlices(u8, &.{ 0xA5, 0x5A }, &rx2);

    // SCI UART
    var uart = try SciUartBus.init(2);
    const uart_if = uart.interface();
    try uart_if.writeAll("AT\r\n");
    try uart_if.flush();
    try std.testing.expectEqualStrings("AT\r\n", State.uart_tx[0..State.uart_tx_len]);
    try std.testing.expect(State.uart_flushed);
    var rx_buf: [8]u8 = undefined;
    const n = try uart_if.read(&rx_buf);
    try std.testing.expectEqualStrings("OK\r\n", rx_buf[0..n]);
    try std.testing.expectEqual(@as(usize, 0), try uart_if.read(&rx_buf));

    // GPIO atomic PCNTR3 adapter + active-low inversion
    var pin_al = GpioPinAdapter.initActiveLow(GpioPinAdapter.encodePin(5, 7));
    try pin_al.interface().setHigh();
    try std.testing.expectEqual(@as(u16, 0x0507), State.gpio_last_pin);
    try std.testing.expectEqual(@as(u8, 0), State.gpio_val); // active-low logical high -> physical 0
    try std.testing.expect(try pin_al.interface().isHigh());

    // GPT PWM adapter
    var pwm = try GptPwmOut.init(3, 0, 120_000_000, 20_000);
    const pwm_if = pwm.interface();
    try pwm_if.setFrequencyHz(20_000);
    try std.testing.expectEqual(@as(u32, 6_000), State.gpt_period);
    try pwm_if.setDutyBps(2_500);
    try std.testing.expectEqual(@as(u32, 1_500), State.gpt_duty);
    // Changing frequency preserves 25% duty cycle.
    try pwm_if.setFrequencyHz(10_000);
    try std.testing.expectEqual(@as(u32, 12_000), State.gpt_period);
    try std.testing.expectEqual(@as(u32, 3_000), State.gpt_duty);

    // SDHI BlockIo adapter
    var sd = SdhiBlockIoAdapter{};
    const bio = sd.blockIo();
    try std.testing.expect(bio.isCardInserted(bio.ptr));
    var cid: [16]u8 = undefined;
    var csd: [16]u8 = undefined;
    try bio.readCidCsd(bio.ptr, &cid, &csd);
    try std.testing.expectEqual(@as(u8, 0x40), csd[0]);
    var tx_sec: [SECTOR_SIZE]u8 = @splat(0x3C);
    var rx_sec: [SECTOR_SIZE]u8 = @splat(0);
    try bio.writeSector(bio.ptr, 4, &tx_sec);
    try bio.readSector(bio.ptr, 4, &rx_sec);
    try std.testing.expectEqualSlices(u8, &tx_sec, &rx_sec);

    // MonotonicClock
    var clk = MonotonicClock.init(State.nowMs, State.delayMs);
    const clk_if = clk.interface();
    const t0 = clk_if.nowMs();
    clk_if.delayMs(45);
    try std.testing.expectEqual(@as(u64, 45), clk_if.elapsedMs(t0));
}
