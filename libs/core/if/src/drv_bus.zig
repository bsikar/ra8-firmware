//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical freestanding, zero-heap driver bus traits (`I2cBus`, `SpiBus`,
//! `UartBus`, `GpioPin`, `PwmOut`, `Clock`, `RegBus`, `BlockIo`) plus
//! composable transport guards (`PowerGatedI2cBus`, `FourCcI2cProxy`,
//! `BlockDeviceBlockIo`, `MmioRegBus`) shared across all `fw_drv_*` packages
//! and concrete `ra8_io` / `ra8_hal` adapters.

const std = @import("std");
const blockdev = @import("blockdev.zig");

// ---------------------------------------------------------------------------
// I2C
// ---------------------------------------------------------------------------

/// Canonical transport errors returned by any `I2cBus` implementation.
pub const I2cError = error{
    Nack,
    BusBusy,
    ArbitrationLost,
    BusError,
    Timeout,
    IoError,
    InvalidArg,
    InvalidLength,
    BusDisabled,
    BusIsolated,
};

/// Unified type-erased 7-bit I2C controller bus trait.
pub const I2cBus = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void,
        read: *const fn (ctx: *anyopaque, addr: u7, buf: []u8) I2cError!void,
        writeRead: *const fn (
            ctx: *anyopaque,
            addr: u7,
            write_data: []const u8,
            read_buf: []u8,
        ) I2cError!void,
    };

    /// Bind any single-item pointer `*T` implementing `write`, `read`, and
    /// `writeRead` to an `I2cBus` vtable at comptime.
    pub fn init(pointer: anytype) I2cBus {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("I2cBus.init expects a single-item pointer");
        }
        const Impl = struct {
            fn writeFn(ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.write(addr, data);
            }
            fn readFn(ctx: *anyopaque, addr: u7, buf: []u8) I2cError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.read(addr, buf);
            }
            fn writeReadFn(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) I2cError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.writeRead(addr, write_data, read_buf);
            }
            const vtable: VTable = .{
                .write = writeFn,
                .read = readFn,
                .writeRead = writeReadFn,
            };
        };
        return .{
            .ctx = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn write(self: I2cBus, addr: u7, data: []const u8) I2cError!void {
        if (data.len == 0) return error.InvalidLength;
        return self.vtable.write(self.ctx, addr, data);
    }

    pub fn read(self: I2cBus, addr: u7, buf: []u8) I2cError!void {
        if (buf.len == 0) return error.InvalidLength;
        return self.vtable.read(self.ctx, addr, buf);
    }

    pub fn writeRead(self: I2cBus, addr: u7, write_data: []const u8, read_buf: []u8) I2cError!void {
        if (write_data.len == 0 or read_buf.len == 0) return error.InvalidLength;
        return self.vtable.writeRead(self.ctx, addr, write_data, read_buf);
    }

    pub fn writeReg(self: I2cBus, addr: u7, reg: u8, value: u8) I2cError!void {
        const frame = [2]u8{ reg, value };
        return self.write(addr, &frame);
    }

    pub fn writeReg8(self: I2cBus, addr: u7, reg: u8, val: u8) I2cError!void {
        return self.writeReg(addr, reg, val);
    }

    pub fn readReg(self: I2cBus, addr: u7, reg: u8) I2cError!u8 {
        const tx = [1]u8{reg};
        var rx: [1]u8 = undefined;
        try self.writeRead(addr, &tx, &rx);
        return rx[0];
    }

    pub fn readReg8(self: I2cBus, addr: u7, reg: u8) I2cError!u8 {
        return self.readReg(addr, reg);
    }

    pub fn readRegs(self: I2cBus, addr: u7, start_reg: u8, buf: []u8) I2cError!void {
        const tx = [1]u8{start_reg};
        return self.writeRead(addr, &tx, buf);
    }

    pub fn readBytes(self: I2cBus, addr: u7, reg: u8, buf: []u8) I2cError!void {
        return self.readRegs(addr, reg, buf);
    }

    pub fn writeReg16Le(self: I2cBus, addr: u7, reg: u8, value: u16) I2cError!void {
        var buf: [3]u8 = undefined;
        buf[0] = reg;
        std.mem.writeInt(u16, buf[1..3], value, .little);
        return self.write(addr, &buf);
    }

    pub fn readReg16Le(self: I2cBus, addr: u7, reg: u8) I2cError!u16 {
        var rx: [2]u8 = undefined;
        try self.writeRead(addr, &.{reg}, &rx);
        return std.mem.readInt(u16, &rx, .little);
    }

    pub fn writeReg16Be(self: I2cBus, addr: u7, reg: u8, value: u16) I2cError!void {
        var buf: [3]u8 = undefined;
        buf[0] = reg;
        std.mem.writeInt(u16, buf[1..3], value, .big);
        return self.write(addr, &buf);
    }

    pub fn readReg16Be(self: I2cBus, addr: u7, reg: u8) I2cError!u16 {
        var rx: [2]u8 = undefined;
        try self.writeRead(addr, &.{reg}, &rx);
        return std.mem.readInt(u16, &rx, .big);
    }

    /// Masked read-modify-write (`(current & ~mask) | (set_bits & mask)`).
    pub fn modifyReg(self: I2cBus, addr: u7, reg: u8, mask: u8, set_bits: u8) I2cError!u8 {
        const current = try self.readReg(addr, reg);
        const updated = (current & ~mask) | (set_bits & mask);
        try self.writeReg(addr, reg, updated);
        return updated;
    }

    /// Clear-then-set read-modify-write (`(cur & ~clear_mask) | set_mask`).
    pub fn updateReg8(self: I2cBus, addr: u7, reg: u8, clear_mask: u8, set_mask: u8) I2cError!u8 {
        const cur = try self.readReg8(addr, reg);
        const next = (cur & ~clear_mask) | set_mask;
        try self.writeReg8(addr, reg, next);
        return next;
    }

    /// Clear-then-set 16-bit little-endian read-modify-write.
    pub fn updateReg16Le(self: I2cBus, addr: u7, reg: u8, clear_mask: u16, set_mask: u16) I2cError!u16 {
        const cur = try self.readReg16Le(addr, reg);
        const next = (cur & ~clear_mask) | set_mask;
        try self.writeReg16Le(addr, reg, next);
        return next;
    }

    /// Read one 8-bit register using a 16-bit big-endian CCI address (e.g. IMX708).
    pub fn readReg16Addr8(self: I2cBus, addr: u7, reg: u16) I2cError!u8 {
        var addr_buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &addr_buf, reg, .big);
        var out: [1]u8 = undefined;
        try self.writeRead(addr, &addr_buf, &out);
        return out[0];
    }

    /// Write one 8-bit register using a 16-bit big-endian CCI address.
    pub fn writeReg16Addr8(self: I2cBus, addr: u7, reg: u16, val: u8) I2cError!void {
        var buf: [3]u8 = undefined;
        std.mem.writeInt(u16, buf[0..2], reg, .big);
        buf[2] = val;
        return self.write(addr, &buf);
    }

    /// Read a big-endian 16-bit value from a 16-bit CCI register address.
    pub fn readReg16Addr16Be(self: I2cBus, addr: u7, reg: u16) I2cError!u16 {
        var addr_buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &addr_buf, reg, .big);
        var out: [2]u8 = undefined;
        try self.writeRead(addr, &addr_buf, &out);
        return std.mem.readInt(u16, &out, .big);
    }

    /// Write a big-endian 16-bit value to a 16-bit CCI register address.
    pub fn writeReg16Addr16Be(self: I2cBus, addr: u7, reg: u16, val: u16) I2cError!void {
        var buf: [4]u8 = undefined;
        std.mem.writeInt(u16, buf[0..2], reg, .big);
        std.mem.writeInt(u16, buf[2..4], val, .big);
        return self.write(addr, &buf);
    }

    /// Read `out.len` contiguous bytes from a 16-bit CCI register address.
    pub fn readReg16AddrBuf(self: I2cBus, addr: u7, reg: u16, out: []u8) I2cError!void {
        var addr_buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &addr_buf, reg, .big);
        return self.writeRead(addr, &addr_buf, out);
    }
};

// ---------------------------------------------------------------------------
// SPI
// ---------------------------------------------------------------------------

/// Canonical transport errors returned by any `SpiBus` implementation.
pub const SpiError = error{
    Busy,
    Timeout,
    Overrun,
    ModeFault,
    InvalidArg,
    InvalidLength,
    NotSupported,
    IoError,
};

/// Unified type-erased synchronous full-duplex SPI bus trait.
pub const SpiBus = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        transfer: *const fn (ctx: *anyopaque, tx: ?[]const u8, rx: ?[]u8) SpiError!void,
        setClockHz: ?*const fn (ctx: *anyopaque, baud_hz: u32, pclk_hz: u32) SpiError!void = null,
    };

    pub fn init(pointer: anytype) SpiBus {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("SpiBus.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn transferFn(ctx: *anyopaque, tx: ?[]const u8, rx: ?[]u8) SpiError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.transfer(tx, rx);
            }
            fn setClockFn(ctx: *anyopaque, baud_hz: u32, pclk_hz: u32) SpiError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.setClockHz(baud_hz, pclk_hz);
            }
            const vtable: VTable = .{
                .transfer = transferFn,
                .setClockHz = if (@hasDecl(T, "setClockHz")) setClockFn else null,
            };
        };
        return .{
            .ctx = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn transfer(self: SpiBus, tx: ?[]const u8, rx: ?[]u8) SpiError!void {
        if (tx == null and rx == null) return error.InvalidLength;
        if (tx) |t| {
            if (rx) |r| {
                if (t.len != r.len) return error.InvalidLength;
            }
            if (t.len == 0) return error.InvalidLength;
        } else if (rx) |r| {
            if (r.len == 0) return error.InvalidLength;
        }
        return self.vtable.transfer(self.ctx, tx, rx);
    }

    pub fn write(self: SpiBus, tx: []const u8) SpiError!void {
        return self.transfer(tx, null);
    }

    pub fn read(self: SpiBus, rx: []u8) SpiError!void {
        return self.transfer(null, rx);
    }

    pub fn writeRead(self: SpiBus, tx: []const u8, rx: []u8) SpiError!void {
        return self.transfer(tx, rx);
    }

    pub fn xfer8(self: SpiBus, tx_byte: u8) SpiError!u8 {
        const tx = [1]u8{tx_byte};
        var rx = [1]u8{0};
        try self.transfer(&tx, &rx);
        return rx[0];
    }

    pub fn setClockHz(self: SpiBus, baud_hz: u32, pclk_hz: u32) SpiError!void {
        if (baud_hz == 0 or pclk_hz == 0) return error.InvalidArg;
        const op = self.vtable.setClockHz orelse return error.NotSupported;
        return op(self.ctx, baud_hz, pclk_hz);
    }
};

// ---------------------------------------------------------------------------
// UART / Byte-Stream Link Transport
// ---------------------------------------------------------------------------

/// Canonical transport errors returned by any `UartBus` implementation.
pub const UartError = error{
    Timeout,
    Overrun,
    Framing,
    Parity,
    Busy,
    Disconnected,
    IoError,
    NotReady,
    BufferFull,
};

/// Unified type-erased UART / byte-stream serial link trait.
pub const UartBus = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ctx: *anyopaque, data: []const u8) UartError!usize,
        read: *const fn (ctx: *anyopaque, out: []u8) UartError!usize,
        flush: ?*const fn (ctx: *anyopaque) UartError!void = null,
    };

    pub fn init(pointer: anytype) UartBus {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("UartBus.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn writeFn(ctx: *anyopaque, data: []const u8) UartError!usize {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.write(data);
            }
            fn readFn(ctx: *anyopaque, out: []u8) UartError!usize {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.read(out);
            }
            fn flushFn(ctx: *anyopaque) UartError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.flush();
            }
            const vtable: VTable = .{
                .write = writeFn,
                .read = readFn,
                .flush = if (@hasDecl(T, "flush")) flushFn else null,
            };
        };
        return .{
            .ctx = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn write(self: UartBus, data: []const u8) UartError!usize {
        return self.vtable.write(self.ctx, data);
    }

    pub fn read(self: UartBus, out: []u8) UartError!usize {
        return self.vtable.read(self.ctx, out);
    }

    pub fn flush(self: UartBus) UartError!void {
        const op = self.vtable.flush orelse return;
        return op(self.ctx);
    }

    /// Writes all bytes in `data` with a bounded zero-progress retry cap so a
    /// stalled UART backend returns `error.Timeout` instead of spinning forever.
    pub fn writeAll(self: UartBus, data: []const u8) UartError!void {
        const max_zero_progress_spins: usize = 64;
        var offset: usize = 0;
        var zero_spins: usize = 0;
        while (offset < data.len) {
            const written = try self.write(data[offset..]);
            if (written == 0) {
                zero_spins += 1;
                if (zero_spins >= max_zero_progress_spins) return error.Timeout;
                continue;
            }
            if (written > data.len - offset) return error.Overrun;
            offset += written;
            zero_spins = 0;
        }
    }
};

// ---------------------------------------------------------------------------
// GPIO
// ---------------------------------------------------------------------------

/// Canonical errors returned by any `GpioPin` implementation.
pub const GpioError = error{
    IoError,
    IoFault,
    PinDisabled,
    UnsupportedMode,
};

/// Logical digital GPIO pin state.
pub const GpioLevel = enum(u1) {
    low = 0,
    high = 1,

    pub fn fromBool(high: bool) GpioLevel {
        return if (high) .high else .low;
    }

    pub fn isHigh(self: GpioLevel) bool {
        return self == .high;
    }
};

/// Unified type-erased digital GPIO pin trait (input or output).
pub const GpioPin = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ctx: *anyopaque) GpioError!GpioLevel,
        write: *const fn (ctx: *anyopaque, level: GpioLevel) GpioError!void,
    };

    pub fn init(pointer: anytype) GpioPin {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("GpioPin.init expects a single-item pointer");
        }
        const Impl = struct {
            fn readFn(ctx: *anyopaque) GpioError!GpioLevel {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.read();
            }
            fn writeFn(ctx: *anyopaque, level: GpioLevel) GpioError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.write(level);
            }
            const vtable: VTable = .{
                .read = readFn,
                .write = writeFn,
            };
        };
        return .{
            .ctx = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn read(self: GpioPin) GpioError!GpioLevel {
        return self.vtable.read(self.ctx);
    }

    pub fn write(self: GpioPin, level: GpioLevel) GpioError!void {
        return self.vtable.write(self.ctx, level);
    }

    pub fn readBool(self: GpioPin) GpioError!bool {
        return (try self.read()) == .high;
    }

    pub fn writeBool(self: GpioPin, high: bool) GpioError!void {
        return self.write(GpioLevel.fromBool(high));
    }

    pub fn isHigh(self: GpioPin) GpioError!bool {
        return (try self.read()) == .high;
    }

    pub fn isLow(self: GpioPin) GpioError!bool {
        return (try self.read()) == .low;
    }

    pub fn setHigh(self: GpioPin) GpioError!void {
        return self.write(.high);
    }

    pub fn setLow(self: GpioPin) GpioError!void {
        return self.write(.low);
    }
};

// ---------------------------------------------------------------------------
// PWM
// ---------------------------------------------------------------------------

/// Canonical errors returned by any `PwmOut` implementation.
pub const PwmError = error{
    InvalidFrequency,
    InvalidDuty,
    PwmDisabled,
    IoFault,
};

/// Maximum PWM duty cycle in basis points (100.00%).
pub const max_duty_bps: u16 = 10_000;

/// Unified type-erased PWM output trait using basis-point duty cycles (`0..10_000`).
pub const PwmOut = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        setFrequencyHz: *const fn (ctx: *anyopaque, freq_hz: u32) PwmError!void,
        setDutyBps: *const fn (ctx: *anyopaque, duty_bps: u16) PwmError!void,
    };

    pub fn init(pointer: anytype) PwmOut {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("PwmOut.init expects a single-item pointer");
        }
        const Impl = struct {
            fn freqFn(ctx: *anyopaque, freq_hz: u32) PwmError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.setFrequencyHz(freq_hz);
            }
            fn dutyFn(ctx: *anyopaque, duty_bps: u16) PwmError!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.setDutyBps(duty_bps);
            }
            const vtable: VTable = .{
                .setFrequencyHz = freqFn,
                .setDutyBps = dutyFn,
            };
        };
        return .{
            .ctx = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn setFrequencyHz(self: PwmOut, freq_hz: u32) PwmError!void {
        if (freq_hz == 0) return error.InvalidFrequency;
        return self.vtable.setFrequencyHz(self.ctx, freq_hz);
    }

    pub fn setDutyBps(self: PwmOut, duty_bps: u16) PwmError!void {
        if (duty_bps > max_duty_bps) return error.InvalidDuty;
        return self.vtable.setDutyBps(self.ctx, duty_bps);
    }

    pub fn disable(self: PwmOut) PwmError!void {
        return self.setDutyBps(0);
    }
};

// ---------------------------------------------------------------------------
// Clock
// ---------------------------------------------------------------------------

/// Unified type-erased monotonic millisecond clock and blocking delay trait.
pub const Clock = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        nowMs: *const fn (ctx: *anyopaque) u64,
        delayMs: *const fn (ctx: *anyopaque, ms: u32) void,
    };

    pub fn init(pointer: anytype) Clock {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("Clock.init expects a single-item pointer");
        }
        const Impl = struct {
            fn nowFn(ctx: *anyopaque) u64 {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.nowMs();
            }
            fn delayFn(ctx: *anyopaque, ms: u32) void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                self.delayMs(ms);
            }
            const vtable: VTable = .{
                .nowMs = nowFn,
                .delayMs = delayFn,
            };
        };
        return .{
            .ctx = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn nowMs(self: Clock) u64 {
        return self.vtable.nowMs(self.ctx);
    }

    pub fn delayMs(self: Clock, ms: u32) void {
        self.vtable.delayMs(self.ctx, ms);
    }

    pub fn sleepMs(self: Clock, ms: u32) void {
        self.delayMs(ms);
    }

    pub fn elapsedMs(self: Clock, start_ms: u64) u64 {
        return self.nowMs() -% start_ms;
    }
};

// ---------------------------------------------------------------------------
// Register Bus (MMIO / Mock)
// ---------------------------------------------------------------------------

/// Canonical errors returned by `RegBus` implementations.
pub const RegBusError = error{
    BusFault,
    Timeout,
    InvalidArg,
    NotInitialized,
    RegisterProtected,
    OscillatorFault,
    RetentionLost,
    WakeDisabledInMode,
    OutOfRange,
    InvalidFormat,
};

/// Unified type-erased 8/16/32-bit register bus backed by MMIO on target or mocks on host.
pub const RegBus = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read8: *const fn (ctx: *anyopaque, offset: usize) RegBusError!u8,
        write8: *const fn (ctx: *anyopaque, offset: usize, value: u8) RegBusError!void,
        read16: *const fn (ctx: *anyopaque, offset: usize) RegBusError!u16,
        write16: *const fn (ctx: *anyopaque, offset: usize, value: u16) RegBusError!void,
        read32: *const fn (ctx: *anyopaque, offset: usize) RegBusError!u32,
        write32: *const fn (ctx: *anyopaque, offset: usize, value: u32) RegBusError!void,
    };

    pub fn read8(self: RegBus, offset: usize) RegBusError!u8 {
        return self.vtable.read8(self.ctx, offset);
    }

    pub fn write8(self: RegBus, offset: usize, value: u8) RegBusError!void {
        return self.vtable.write8(self.ctx, offset, value);
    }

    pub fn read16(self: RegBus, offset: usize) RegBusError!u16 {
        return self.vtable.read16(self.ctx, offset);
    }

    pub fn write16(self: RegBus, offset: usize, value: u16) RegBusError!void {
        return self.vtable.write16(self.ctx, offset, value);
    }

    pub fn read32(self: RegBus, offset: usize) RegBusError!u32 {
        return self.vtable.read32(self.ctx, offset);
    }

    pub fn write32(self: RegBus, offset: usize, value: u32) RegBusError!void {
        return self.vtable.write32(self.ctx, offset, value);
    }
};

/// Direct volatile MMIO adapter for freestanding Cortex-M targets.
pub const MmioRegBus = struct {
    base_addr: usize,

    pub fn init(base_addr: usize) MmioRegBus {
        return .{ .base_addr = base_addr };
    }

    pub fn bus(self: *MmioRegBus) RegBus {
        return .{
            .ctx = self,
            .vtable = &vtable,
        };
    }

    pub fn interface(self: *MmioRegBus) RegBus {
        return self.bus();
    }

    const vtable: RegBus.VTable = .{
        .read8 = read8Impl,
        .write8 = write8Impl,
        .read16 = read16Impl,
        .write16 = write16Impl,
        .read32 = read32Impl,
        .write32 = write32Impl,
    };

    fn read8Impl(ctx: *anyopaque, offset: usize) RegBusError!u8 {
        const self: *const MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *const volatile u8 = @ptrFromInt(self.base_addr + offset);
        return reg.*;
    }

    fn write8Impl(ctx: *anyopaque, offset: usize, value: u8) RegBusError!void {
        const self: *MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *volatile u8 = @ptrFromInt(self.base_addr + offset);
        reg.* = value;
    }

    fn read16Impl(ctx: *anyopaque, offset: usize) RegBusError!u16 {
        const self: *const MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *const volatile u16 = @ptrFromInt(self.base_addr + offset);
        return reg.*;
    }

    fn write16Impl(ctx: *anyopaque, offset: usize, value: u16) RegBusError!void {
        const self: *MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *volatile u16 = @ptrFromInt(self.base_addr + offset);
        reg.* = value;
    }

    fn read32Impl(ctx: *anyopaque, offset: usize) RegBusError!u32 {
        const self: *const MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *const volatile u32 = @ptrFromInt(self.base_addr + offset);
        return reg.*;
    }

    fn write32Impl(ctx: *anyopaque, offset: usize, value: u32) RegBusError!void {
        const self: *MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *volatile u32 = @ptrFromInt(self.base_addr + offset);
        reg.* = value;
    }
};

// ---------------------------------------------------------------------------
// Sector Block I/O & BlockDevice Bridge
// ---------------------------------------------------------------------------

pub const SECTOR_SIZE: usize = blockdev.block_bytes;

/// Canonical errors returned by `BlockIo` sector operations.
pub const BlockIoError = error{
    IoError,
    Timeout,
    NotReady,
    BufferFull,
    MediaRemoved,
    OutOfRange,
    WriteProtected,
};

/// Unified 512-byte sector block I/O seam (compatible with `fw_drv_comms` SDHI/FAT32
/// and directly bridgeable from `fw_if.BlockDevice` / `ra8_io.blockdev`).
pub const BlockIo = struct {
    ptr: *anyopaque,
    isCardInserted: *const fn (ptr: *anyopaque) bool,
    isWriteProtected: *const fn (ptr: *anyopaque) bool,
    readCidCsd: *const fn (ptr: *anyopaque, cid_out: *[16]u8, csd_out: *[16]u8) BlockIoError!void,
    readSector: *const fn (ptr: *anyopaque, lba: u32, out: *[SECTOR_SIZE]u8) BlockIoError!void,
    writeSector: *const fn (ptr: *anyopaque, lba: u32, data: *const [SECTOR_SIZE]u8) BlockIoError!void,
    syncHardware: ?*const fn (ptr: *anyopaque) BlockIoError!void = null,
};

/// Adapter bridging any `fw_if.BlockDevice` (e.g. `ra8_io` SDHI/RAM/MRAM/XSPI
/// block device) into `BlockIo` with SDHC v2.0 CSD capacity synthesis.
pub const BlockDeviceBlockIo = struct {
    bd: blockdev.BlockDevice,
    card_detect: ?GpioPin = null,
    card_detect_active_low: bool = true,
    write_protect: ?GpioPin = null,
    write_protect_active_high: bool = true,
    read_only_override: bool = false,

    pub fn init(bd: blockdev.BlockDevice) BlockDeviceBlockIo {
        return .{ .bd = bd };
    }

    pub fn blockIo(self: *BlockDeviceBlockIo) BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = isCardInsertedImpl,
            .isWriteProtected = isWriteProtectedImpl,
            .readCidCsd = readCidCsdImpl,
            .readSector = readSectorImpl,
            .writeSector = writeSectorImpl,
            .syncHardware = syncHardwareImpl,
        };
    }

    fn mapErr(err: blockdev.Error) BlockIoError {
        return switch (err) {
            error.OutOfRange => error.OutOfRange,
            error.AccessDenied => error.WriteProtected,
            error.NotInitialized, error.Busy, error.InvalidState => error.NotReady,
            error.NoMem => error.BufferFull,
            else => error.IoError,
        };
    }

    fn isCardInsertedImpl(raw: *anyopaque) bool {
        const self: *const BlockDeviceBlockIo = @ptrCast(@alignCast(raw));
        if (self.card_detect) |pin| {
            const high = pin.isHigh() catch return false;
            return if (self.card_detect_active_low) !high else high;
        }
        const caps = self.bd.getCaps() catch return false;
        return caps.block_count > 0;
    }

    fn isWriteProtectedImpl(raw: *anyopaque) bool {
        const self: *const BlockDeviceBlockIo = @ptrCast(@alignCast(raw));
        if (self.read_only_override) return true;
        if (self.write_protect) |pin| {
            const high = pin.isHigh() catch return true;
            return if (self.write_protect_active_high) high else !high;
        }
        const caps = self.bd.getCaps() catch return false;
        return caps.read_only;
    }

    fn readCidCsdImpl(raw: *anyopaque, cid_out: *[16]u8, csd_out: *[16]u8) BlockIoError!void {
        const self: *const BlockDeviceBlockIo = @ptrCast(@alignCast(raw));
        if (!isCardInsertedImpl(raw)) return error.MediaRemoved;
        const caps = self.bd.getCaps() catch |err| return mapErr(err);
        if (caps.block_count == 0) return error.NotReady;

        cid_out.* = .{
            0x03, 'R',  'A',  'R',  'A',  '8',  'B',  'D',
            0x10, 0x00, 0x00, 0x00, 0x01, 0x01, 0xA1, 0x01,
        };

        // Synthesize SDHC/SDXC CSD v2.0 encoding block_count = (c_size + 1) * 1024.
        const units: u32 = if (caps.block_count >= 1024) (caps.block_count / 1024) - 1 else 0;
        const c_size: u22 = @intCast(@min(units, std.math.maxInt(u22)));
        @memset(csd_out, 0);
        csd_out[0] = 0x40; // CSD_STRUCTURE = 1 (v2.0)
        csd_out[3] = 0x32; // TRAN_SPEED = 25 MHz
        csd_out[7] = @intCast((c_size >> 16) & 0x3F);
        csd_out[8] = @intCast((c_size >> 8) & 0xFF);
        csd_out[9] = @intCast(c_size & 0xFF);
        if (caps.read_only or self.read_only_override) {
            csd_out[14] |= 0x10; // TMP_WRITE_PROTECT
        }
    }

    fn readSectorImpl(raw: *anyopaque, lba: u32, out: *[SECTOR_SIZE]u8) BlockIoError!void {
        const self: *const BlockDeviceBlockIo = @ptrCast(@alignCast(raw));
        if (!isCardInsertedImpl(raw)) return error.MediaRemoved;
        self.bd.readBlocks(lba, 1, out) catch |err| return mapErr(err);
    }

    fn writeSectorImpl(raw: *anyopaque, lba: u32, data: *const [SECTOR_SIZE]u8) BlockIoError!void {
        const self: *const BlockDeviceBlockIo = @ptrCast(@alignCast(raw));
        if (!isCardInsertedImpl(raw)) return error.MediaRemoved;
        if (isWriteProtectedImpl(raw)) return error.WriteProtected;
        self.bd.writeBlocks(lba, 1, data) catch |err| return mapErr(err);
    }

    fn syncHardwareImpl(raw: *anyopaque) BlockIoError!void {
        const self: *const BlockDeviceBlockIo = @ptrCast(@alignCast(raw));
        self.bd.syncDevice() catch |err| return mapErr(err);
    }
};

// ---------------------------------------------------------------------------
// Power-Gated Isolator I2C Guard
// ---------------------------------------------------------------------------

/// `I2cBus` wrapper enforcing `I_off` / level-translator isolator power gating
/// (e.g. `PCA9306DCUR` + `SN74AXC1T45` behind `TP_PWR_EN` or a switched sensor
/// rail). Blocks every I2C transaction before it touches the underlying bus
/// whenever the power gate is off, preventing back-powering through ESD diodes.
pub const PowerGatedI2cBus = struct {
    pub const GatePredicate = *const fn (ctx: ?*anyopaque) bool;

    inner: I2cBus,
    gate_pin: ?GpioPin = null,
    gate_active_high: bool = true,
    gate_fn: ?GatePredicate = null,
    gate_ctx: ?*anyopaque = null,
    enabled: bool = true,
    blocked_error: I2cError = error.BusIsolated,
    blocked_count: u32 = 0,

    pub fn init(inner: I2cBus, gate_pin: ?GpioPin) PowerGatedI2cBus {
        return .{
            .inner = inner,
            .gate_pin = gate_pin,
        };
    }

    pub fn initWithPredicate(
        inner: I2cBus,
        gate_fn: GatePredicate,
        gate_ctx: ?*anyopaque,
    ) PowerGatedI2cBus {
        return .{
            .inner = inner,
            .gate_fn = gate_fn,
            .gate_ctx = gate_ctx,
        };
    }

    pub fn setEnabled(self: *PowerGatedI2cBus, enabled: bool) void {
        self.enabled = enabled;
    }

    pub fn isPowered(self: *const PowerGatedI2cBus) bool {
        if (!self.enabled) return false;
        if (self.gate_fn) |pred| {
            if (!pred(self.gate_ctx)) return false;
        }
        if (self.gate_pin) |pin| {
            const high = pin.isHigh() catch return false;
            return if (self.gate_active_high) high else !high;
        }
        return true;
    }

    pub fn bus(self: *PowerGatedI2cBus) I2cBus {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    pub fn interface(self: *PowerGatedI2cBus) I2cBus {
        return self.bus();
    }

    const vtable: I2cBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .writeRead = writeReadImpl,
    };

    fn checkGate(self: *PowerGatedI2cBus) I2cError!void {
        if (!self.isPowered()) {
            self.blocked_count +|= 1;
            return self.blocked_error;
        }
    }

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void {
        const self: *PowerGatedI2cBus = @ptrCast(@alignCast(ctx));
        try self.checkGate();
        return self.inner.write(addr, data);
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) I2cError!void {
        const self: *PowerGatedI2cBus = @ptrCast(@alignCast(ctx));
        try self.checkGate();
        return self.inner.read(addr, buf);
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) I2cError!void {
        const self: *PowerGatedI2cBus = @ptrCast(@alignCast(ctx));
        try self.checkGate();
        return self.inner.writeRead(addr, write_data, read_buf);
    }
};

// ---------------------------------------------------------------------------
// 4CC I2C Proxy Wrapper (TPS25751S I2Cr / I2Cw Tunnel)
// ---------------------------------------------------------------------------

/// `I2cBus` wrapper tunneling I2C reads and writes through a USB-PD controller's
/// 4CC `I2Cr`/`I2Cw` host command interface (e.g. TI TPS25751S bridging host
/// `I2C_SYS` to a private `I2C_PD_LOCAL` bus hosting `BQ25798`).
pub const FourCcI2cProxy = struct {
    pub const max_payload_bytes: usize = 16;
    pub const default_cmd_reg: u8 = 0x08;
    pub const default_data_reg: u8 = 0x09;

    upstream: I2cBus,
    clock: Clock,
    controller_addr: u7,
    cmd_reg: u8 = default_cmd_reg,
    data_reg: u8 = default_data_reg,
    poll_interval_ms: u32 = 1,
    max_poll_attempts: u16 = 50,

    pub fn init(upstream: I2cBus, clock: Clock, controller_addr: u7) FourCcI2cProxy {
        return .{
            .upstream = upstream,
            .clock = clock,
            .controller_addr = controller_addr,
        };
    }

    pub fn bus(self: *FourCcI2cProxy) I2cBus {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    pub fn interface(self: *FourCcI2cProxy) I2cBus {
        return self.bus();
    }

    const vtable: I2cBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .writeRead = writeReadImpl,
    };

    fn writeBlock(self: *const FourCcI2cProxy, reg_addr: u8, payload: []const u8) I2cError!void {
        if (payload.len > 64) return error.InvalidLength;
        var frame: [66]u8 = undefined;
        frame[0] = reg_addr;
        frame[1] = @intCast(payload.len);
        @memcpy(frame[2 .. 2 + payload.len], payload);
        return self.upstream.write(self.controller_addr, frame[0 .. 2 + payload.len]);
    }

    fn waitCmdComplete(self: *const FourCcI2cProxy) I2cError!void {
        var attempt: u16 = 0;
        while (attempt < self.max_poll_attempts) : (attempt += 1) {
            var raw: [5]u8 = undefined;
            try self.upstream.writeRead(self.controller_addr, &.{self.cmd_reg}, &raw);
            if (raw[0] < 4) return error.InvalidLength;
            if (std.mem.eql(u8, raw[1..5], &.{ 0, 0, 0, 0 })) return;
            if (std.mem.eql(u8, raw[1..5], "!CMD")) return error.IoError;
            self.clock.delayMs(self.poll_interval_ms);
        }
        return error.Timeout;
    }

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void {
        const self: *FourCcI2cProxy = @ptrCast(@alignCast(ctx));
        if (data.len == 0 or data.len > max_payload_bytes) return error.InvalidLength;

        var data1: [3 + max_payload_bytes]u8 = undefined;
        data1[0] = addr;
        data1[1] = @intCast(data.len);
        data1[2] = 0x00;
        @memcpy(data1[3 .. 3 + data.len], data);

        self.writeBlock(self.data_reg, data1[0 .. 3 + data.len]) catch return error.IoError;
        self.writeBlock(self.cmd_reg, "I2Cw") catch return error.IoError;
        try self.waitCmdComplete();

        var resp: [2]u8 = undefined;
        try self.upstream.writeRead(self.controller_addr, &.{self.data_reg}, &resp);
        if (resp[0] < 1) return error.InvalidLength;
        if (resp[1] != 0x00) return error.Nack;
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) I2cError!void {
        return writeReadImpl(ctx, addr, &.{0x00}, buf);
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) I2cError!void {
        const self: *FourCcI2cProxy = @ptrCast(@alignCast(ctx));
        if (write_data.len != 1 or read_buf.len == 0 or read_buf.len > max_payload_bytes) {
            return error.InvalidLength;
        }

        const req = [3]u8{ addr, write_data[0], @intCast(read_buf.len) };
        self.writeBlock(self.data_reg, &req) catch return error.IoError;
        self.writeBlock(self.cmd_reg, "I2Cr") catch return error.IoError;
        try self.waitCmdComplete();

        var resp: [2 + max_payload_bytes]u8 = undefined;
        const need = 1 + read_buf.len;
        try self.upstream.writeRead(self.controller_addr, &.{self.data_reg}, resp[0 .. 1 + need]);
        if (resp[0] < 1) return error.InvalidLength;
        if (resp[1] != 0x00) return error.Nack;
        if (resp[0] < need) return error.InvalidLength;
        @memcpy(read_buf, resp[2 .. 2 + read_buf.len]);
    }
};

// ---------------------------------------------------------------------------
// Unit Tests
// ---------------------------------------------------------------------------

test "I2cBus register helpers, validation, and comptime init work cleanly" {
    const FakeI2c = struct {
        regs: [256]u8 = @splat(0),
        expected_addr: u7 = 0x48,
        calls: usize = 0,

        pub fn write(self: *@This(), addr: u7, data: []const u8) I2cError!void {
            self.calls += 1;
            if (addr != self.expected_addr) return error.Nack;
            var reg_idx: usize = data[0];
            for (data[1..]) |b| {
                self.regs[reg_idx & 0xFF] = b;
                reg_idx += 1;
            }
        }

        pub fn read(self: *@This(), addr: u7, buf: []u8) I2cError!void {
            self.calls += 1;
            if (addr != self.expected_addr) return error.Nack;
            for (buf, 0..) |*slot, i| slot.* = self.regs[i & 0xFF];
        }

        pub fn writeRead(self: *@This(), addr: u7, tx: []const u8, rx: []u8) I2cError!void {
            self.calls += 1;
            if (addr != self.expected_addr) return error.Nack;
            var reg_idx: usize = tx[0];
            for (rx) |*slot| {
                slot.* = self.regs[reg_idx & 0xFF];
                reg_idx += 1;
            }
        }
    };

    var fake: FakeI2c = .{};
    const i2c = I2cBus.init(&fake);

    var empty_rx: [0]u8 = .{};
    try std.testing.expectError(error.InvalidLength, i2c.write(0x48, &.{}));
    try std.testing.expectError(error.InvalidLength, i2c.read(0x48, &empty_rx));
    try std.testing.expectError(error.InvalidLength, i2c.writeRead(0x48, &.{0}, &empty_rx));
    try std.testing.expectEqual(@as(usize, 0), fake.calls);

    try i2c.writeReg8(0x48, 0x10, 0xA5);
    try std.testing.expectEqual(@as(u8, 0xA5), try i2c.readReg8(0x48, 0x10));
    try std.testing.expectEqual(@as(u8, 0xA3), try i2c.modifyReg(0x48, 0x10, 0x0F, 0x03));
    try std.testing.expectEqual(@as(u8, 0xAB), try i2c.updateReg8(0x48, 0x10, 0x04, 0x08));

    try i2c.writeReg16Le(0x48, 0x20, 0x1234);
    try std.testing.expectEqual(@as(u16, 0x1234), try i2c.readReg16Le(0x48, 0x20));
    try i2c.writeReg16Be(0x48, 0x30, 0xABCD);
    try std.testing.expectEqual(@as(u16, 0xABCD), try i2c.readReg16Be(0x48, 0x30));
    try std.testing.expectError(error.Nack, i2c.readReg(0x49, 0x10));
}

test "PowerGatedI2cBus blocks I2C transactions when GPIO or predicate gate is off" {
    const FakeI2c = struct {
        tx_count: usize = 0,
        last_val: u8 = 0,

        pub fn write(self: *@This(), _: u7, data: []const u8) I2cError!void {
            self.tx_count += 1;
            self.last_val = data[data.len - 1];
        }
        pub fn read(self: *@This(), _: u7, buf: []u8) I2cError!void {
            self.tx_count += 1;
            @memset(buf, self.last_val);
        }
        pub fn writeRead(self: *@This(), _: u7, _: []const u8, rx: []u8) I2cError!void {
            self.tx_count += 1;
            @memset(rx, self.last_val);
        }
    };

    const FakePin = struct {
        level: GpioLevel = .low,
        fail: bool = false,

        pub fn read(self: *@This()) GpioError!GpioLevel {
            if (self.fail) return error.IoError;
            return self.level;
        }
        pub fn write(self: *@This(), level: GpioLevel) GpioError!void {
            if (self.fail) return error.IoError;
            self.level = level;
        }
    };

    var raw_i2c: FakeI2c = .{};
    var rail_en: FakePin = .{ .level = .low };
    var guard = PowerGatedI2cBus.init(I2cBus.init(&raw_i2c), GpioPin.init(&rail_en));
    const guarded = guard.interface();

    try std.testing.expect(!guard.isPowered());
    try std.testing.expectError(error.BusIsolated, guarded.writeReg8(0x24, 0x01, 0x55));
    try std.testing.expectError(error.BusIsolated, guarded.readReg8(0x24, 0x01));
    try std.testing.expectEqual(@as(usize, 0), raw_i2c.tx_count);
    try std.testing.expectEqual(@as(u32, 2), guard.blocked_count);

    rail_en.level = .high;
    try std.testing.expect(guard.isPowered());
    try guarded.writeReg8(0x24, 0x01, 0x55);
    try std.testing.expectEqual(@as(u8, 0x55), try guarded.readReg8(0x24, 0x01));
    try std.testing.expectEqual(@as(usize, 2), raw_i2c.tx_count);

    rail_en.fail = true;
    try std.testing.expectError(error.BusIsolated, guarded.writeReg8(0x24, 0x01, 0xAA));
    try std.testing.expectEqual(@as(usize, 2), raw_i2c.tx_count);
    try std.testing.expectEqual(@as(u32, 3), guard.blocked_count);

    rail_en.fail = false;
    guard.setEnabled(false);
    try std.testing.expectError(error.BusIsolated, guarded.readReg8(0x24, 0x01));
    try std.testing.expectEqual(@as(usize, 2), raw_i2c.tx_count);
}

test "FourCcI2cProxy tunnels I2Cw and I2Cr commands and handles NACK, !CMD, and timeout" {
    const FakePd = struct {
        target_addr: u7 = 0x6B,
        target_regs: [256]u8 = @splat(0),
        cmd: [4]u8 = .{ 0, 0, 0, 0 },
        data1: [20]u8 = @splat(0),
        data1_len: u8 = 0,
        reject_cmd: bool = false,
        hang_cmd: bool = false,

        pub fn write(self: *@This(), addr: u7, data: []const u8) I2cError!void {
            if (addr != 0x20 or data.len < 2) return error.Nack;
            const reg = data[0];
            const len = data[1];
            const payload = data[2 .. 2 + len];
            if (reg == FourCcI2cProxy.default_data_reg) {
                self.data1_len = len;
                @memcpy(self.data1[0..len], payload);
            } else if (reg == FourCcI2cProxy.default_cmd_reg and len == 4) {
                if (self.reject_cmd) {
                    self.cmd = "!CMD".*;
                    return;
                }
                if (self.hang_cmd) {
                    self.cmd = payload[0..4].*;
                    return;
                }
                if (std.mem.eql(u8, payload, "I2Cw")) {
                    const t_addr: u7 = @truncate(self.data1[0]);
                    const t_len: usize = self.data1[1];
                    if (t_addr != self.target_addr or t_len < 2) {
                        self.data1[0] = 0x01;
                        self.data1_len = 1;
                    } else {
                        const r0 = self.data1[3];
                        for (self.data1[4 .. 3 + t_len], 0..) |b, i| {
                            self.target_regs[(r0 + i) & 0xFF] = b;
                        }
                        self.data1[0] = 0x00;
                        self.data1_len = 1;
                    }
                    self.cmd = .{ 0, 0, 0, 0 };
                } else if (std.mem.eql(u8, payload, "I2Cr")) {
                    const t_addr: u7 = @truncate(self.data1[0]);
                    const r0 = self.data1[1];
                    const n: usize = self.data1[2];
                    if (t_addr != self.target_addr) {
                        self.data1[0] = 0x01;
                        self.data1_len = 1;
                    } else {
                        self.data1[0] = 0x00;
                        for (0..n) |i| self.data1[1 + i] = self.target_regs[(r0 + i) & 0xFF];
                        self.data1_len = @intCast(1 + n);
                    }
                    self.cmd = .{ 0, 0, 0, 0 };
                }
            }
        }

        pub fn read(_: *@This(), _: u7, _: []u8) I2cError!void {
            return error.Nack;
        }

        pub fn writeRead(self: *@This(), addr: u7, tx: []const u8, rx: []u8) I2cError!void {
            if (addr != 0x20 or tx.len != 1) return error.Nack;
            if (tx[0] == FourCcI2cProxy.default_cmd_reg) {
                rx[0] = 4;
                @memcpy(rx[1..5], &self.cmd);
            } else if (tx[0] == FourCcI2cProxy.default_data_reg) {
                rx[0] = self.data1_len;
                const copy_n = @min(rx.len - 1, self.data1_len);
                @memcpy(rx[1 .. 1 + copy_n], self.data1[0..copy_n]);
            }
        }
    };

    const FakeClk = struct {
        now: u64 = 0,
        pub fn nowMs(self: *@This()) u64 {
            return self.now;
        }
        pub fn delayMs(self: *@This(), ms: u32) void {
            self.now += ms;
        }
    };

    var pd: FakePd = .{};
    pd.target_regs[0x48] = 0x19;
    var clk: FakeClk = .{};
    var proxy = FourCcI2cProxy.init(I2cBus.init(&pd), Clock.init(&clk), 0x20);
    const bus_if = proxy.interface();

    try std.testing.expectEqual(@as(u8, 0x19), try bus_if.readReg8(0x6B, 0x48));
    try bus_if.writeReg16Be(0x6B, 0x01, 0x0348);
    try std.testing.expectEqual(@as(u16, 0x0348), try bus_if.readReg16Be(0x6B, 0x01));

    try std.testing.expectError(error.Nack, bus_if.readReg8(0x50, 0x00));

    pd.reject_cmd = true;
    try std.testing.expectError(error.IoError, bus_if.readReg8(0x6B, 0x48));
    pd.reject_cmd = false;

    pd.hang_cmd = true;
    proxy.max_poll_attempts = 4;
    try std.testing.expectError(error.Timeout, bus_if.readReg8(0x6B, 0x48));
    try std.testing.expectEqual(@as(u64, 4), clk.now);
}

test "SpiBus, UartBus, GpioPin, PwmOut, Clock, MmioRegBus, and BlockDeviceBlockIo work end-to-end" {
    const FakeSpi = struct {
        baud_hz: u32 = 0,
        pub fn transfer(_: *@This(), tx: ?[]const u8, rx: ?[]u8) SpiError!void {
            if (rx) |r| {
                for (r, 0..) |*slot, i| {
                    slot.* = if (tx) |t| t[i] ^ 0xFF else 0xAA;
                }
            }
        }
        pub fn setClockHz(self: *@This(), baud_hz: u32, _: u32) SpiError!void {
            self.baud_hz = baud_hz;
        }
    };
    var fspi: FakeSpi = .{};
    const spi = SpiBus.init(&fspi);
    try std.testing.expectEqual(@as(u8, 0xA5), try spi.xfer8(0x5A));
    try spi.setClockHz(12_000_000, 120_000_000);
    try std.testing.expectEqual(@as(u32, 12_000_000), fspi.baud_hz);
    try std.testing.expectError(error.InvalidLength, spi.transfer(null, null));

    const FakeUart = struct {
        buf: [16]u8 = @splat(0),
        len: usize = 0,
        flushed: bool = false,
        pub fn write(self: *@This(), data: []const u8) UartError!usize {
            const n = @min(data.len, 2);
            @memcpy(self.buf[self.len .. self.len + n], data[0..n]);
            self.len += n;
            return n;
        }
        pub fn read(_: *@This(), _: []u8) UartError!usize {
            return 0;
        }
        pub fn flush(self: *@This()) UartError!void {
            self.flushed = true;
        }
    };
    var fuart: FakeUart = .{};
    const uart = UartBus.init(&fuart);
    try uart.writeAll("AT+OK");
    try uart.flush();
    try std.testing.expectEqualStrings("AT+OK", fuart.buf[0..fuart.len]);
    try std.testing.expect(fuart.flushed);

    const FakePwm = struct {
        freq: u32 = 0,
        duty: u16 = 0,
        pub fn setFrequencyHz(self: *@This(), f: u32) PwmError!void {
            self.freq = f;
        }
        pub fn setDutyBps(self: *@This(), d: u16) PwmError!void {
            self.duty = d;
        }
    };
    var fpwm: FakePwm = .{};
    const pwm = PwmOut.init(&fpwm);
    try std.testing.expectError(error.InvalidFrequency, pwm.setFrequencyHz(0));
    try std.testing.expectError(error.InvalidDuty, pwm.setDutyBps(10_001));
    try pwm.setFrequencyHz(20_000);
    try pwm.setDutyBps(5_000);
    try std.testing.expectEqual(@as(u32, 20_000), fpwm.freq);
    try std.testing.expectEqual(@as(u16, 5_000), fpwm.duty);

    var backing: [8]u32 align(4) = @splat(0);
    var mmio = MmioRegBus.init(@intFromPtr(&backing));
    const rb = mmio.bus();
    try rb.write8(0, 0x5A);
    try rb.write16(4, 0xBEEF);
    try rb.write32(8, 0xCAFE_BABE);
    try std.testing.expectEqual(@as(u8, 0x5A), try rb.read8(0));
    try std.testing.expectEqual(@as(u16, 0xBEEF), try rb.read16(4));
    try std.testing.expectEqual(@as(u32, 0xCAFE_BABE), try rb.read32(8));

    const RamDisk = struct {
        data: [2 * SECTOR_SIZE]u8 = @splat(0),
        pub fn read(self: *@This(), lba: u32, count: u32, dst: []u8) blockdev.Error!void {
            if (lba + count > 2) return error.OutOfRange;
            const s = @as(usize, lba) * SECTOR_SIZE;
            const l = @as(usize, count) * SECTOR_SIZE;
            @memcpy(dst[0..l], self.data[s .. s + l]);
        }
        pub fn write(self: *@This(), lba: u32, count: u32, src: []const u8) blockdev.Error!void {
            if (lba + count > 2) return error.OutOfRange;
            const s = @as(usize, lba) * SECTOR_SIZE;
            const l = @as(usize, count) * SECTOR_SIZE;
            @memcpy(self.data[s .. s + l], src[0..l]);
        }
        pub fn getCaps(_: *@This()) blockdev.Error!blockdev.Caps {
            return .{
                .block_count = 2048,
                .erase_unit_blocks = 1,
                .program_size_bytes = SECTOR_SIZE,
                .logical_block_bytes = SECTOR_SIZE,
            };
        }
    };
    var ram: RamDisk = .{};
    var bd_adapter = BlockDeviceBlockIo.init(blockdev.BlockDevice.init(&ram));
    const bio = bd_adapter.blockIo();
    try std.testing.expect(bio.isCardInserted(bio.ptr));
    try std.testing.expect(!bio.isWriteProtected(bio.ptr));
    var cid: [16]u8 = undefined;
    var csd: [16]u8 = undefined;
    try bio.readCidCsd(bio.ptr, &cid, &csd);
    try std.testing.expectEqual(@as(u8, 0x40), csd[0]);
    var tx_sec: [SECTOR_SIZE]u8 = @splat(0x7E);
    var rx_sec: [SECTOR_SIZE]u8 = @splat(0);
    try bio.writeSector(bio.ptr, 1, &tx_sec);
    try bio.readSector(bio.ptr, 1, &rx_sec);
    try std.testing.expectEqualSlices(u8, &tx_sec, &rx_sec);
}
