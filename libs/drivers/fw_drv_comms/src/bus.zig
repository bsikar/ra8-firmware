//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-dep freestanding hardware vtable traits (`LinkTransport`, `GpioPin`,
//! `Clock`, `BlockIo`) and deterministic zero-heap mocks for host testing.

const std = @import("std");

pub const BusError = error{
    IoError,
    Timeout,
    NotReady,
    BufferFull,
    MediaRemoved,
    OutOfRange,
    WriteProtected,
};

/// Byte-stream transport for SPI-framed or UART AT link to ESP32-C6.
pub const LinkTransport = struct {
    ptr: *anyopaque,
    write: *const fn (ptr: *anyopaque, data: []const u8) BusError!usize,
    read: *const fn (ptr: *anyopaque, out: []u8) BusError!usize,
    flush: ?*const fn (ptr: *anyopaque) void = null,

    pub fn writeAll(self: LinkTransport, data: []const u8) BusError!void {
        var off: usize = 0;
        while (off < data.len) {
            const n = try self.write(self.ptr, data[off..]);
            if (n == 0) return BusError.Timeout;
            off += n;
        }
    }
};

pub const GpioPin = struct {
    ptr: *anyopaque,
    setHigh: *const fn (ptr: *anyopaque, high: bool) void,
    readHigh: *const fn (ptr: *anyopaque) bool,
};

pub const Clock = struct {
    ptr: *anyopaque,
    nowMs: *const fn (ptr: *anyopaque) u64,
    sleepMs: *const fn (ptr: *anyopaque, ms: u32) void,
};

pub const SECTOR_SIZE: usize = 512;

/// Raw SDHI hardware block I/O vtable (512-byte sector granularity).
pub const BlockIo = struct {
    ptr: *anyopaque,
    isCardInserted: *const fn (ptr: *anyopaque) bool,
    isWriteProtected: *const fn (ptr: *anyopaque) bool,
    readCidCsd: *const fn (ptr: *anyopaque, cid_out: *[16]u8, csd_out: *[16]u8) BusError!void,
    readSector: *const fn (ptr: *anyopaque, lba: u32, out: *[SECTOR_SIZE]u8) BusError!void,
    writeSector: *const fn (ptr: *anyopaque, lba: u32, data: *const [SECTOR_SIZE]u8) BusError!void,
    syncHardware: ?*const fn (ptr: *anyopaque) BusError!void = null,
};

// ---------------------------------------------------------------------------
// Deterministic Zero-Heap Mocks (for host tests & EIL simulation)
// ---------------------------------------------------------------------------

pub const MockGpioPin = struct {
    high: bool = false,
    transitions: u32 = 0,

    pub fn pin(self: *MockGpioPin) GpioPin {
        return .{
            .ptr = @ptrCast(self),
            .setHigh = setFn,
            .readHigh = readFn,
        };
    }

    fn setFn(raw: *anyopaque, high: bool) void {
        const self: *MockGpioPin = @ptrCast(@alignCast(raw));
        if (self.high != high) {
            self.high = high;
            self.transitions += 1;
        }
    }

    fn readFn(raw: *anyopaque) bool {
        const self: *MockGpioPin = @ptrCast(@alignCast(raw));
        return self.high;
    }
};

pub const MockClock = struct {
    now_ms: u64 = 0,
    slept_ms: u64 = 0,

    pub fn clock(self: *MockClock) Clock {
        return .{
            .ptr = @ptrCast(self),
            .nowMs = nowFn,
            .sleepMs = sleepFn,
        };
    }

    fn nowFn(raw: *anyopaque) u64 {
        const self: *MockClock = @ptrCast(@alignCast(raw));
        return self.now_ms;
    }

    fn sleepFn(raw: *anyopaque, ms: u32) void {
        const self: *MockClock = @ptrCast(@alignCast(raw));
        self.now_ms += ms;
        self.slept_ms += ms;
    }
};

pub const MockLinkTransport = struct {
    tx_buf: [2048]u8 = @splat(0),
    tx_len: usize = 0,
    rx_buf: [4096]u8 = @splat(0),
    rx_pos: usize = 0,
    rx_len: usize = 0,
    max_read_chunk: usize = 4096,
    force_timeout: bool = false,
    force_io_error: bool = false,
    auto_ok_after_flush: bool = false,
    flushed: bool = false,

    pub fn transport(self: *MockLinkTransport) LinkTransport {
        return .{
            .ptr = @ptrCast(self),
            .write = writeFn,
            .read = readFn,
            .flush = flushFn,
        };
    }

    pub fn queueRx(self: *MockLinkTransport, bytes: []const u8) void {
        const avail = self.rx_buf.len - self.rx_len;
        const n = @min(bytes.len, avail);
        @memcpy(self.rx_buf[self.rx_len .. self.rx_len + n], bytes[0..n]);
        self.rx_len += n;
    }

    pub fn clearRx(self: *MockLinkTransport) void {
        self.rx_pos = 0;
        self.rx_len = 0;
    }

    pub fn clearTx(self: *MockLinkTransport) void {
        self.tx_len = 0;
    }

    pub fn txSlice(self: *const MockLinkTransport) []const u8 {
        return self.tx_buf[0..self.tx_len];
    }

    fn writeFn(raw: *anyopaque, data: []const u8) BusError!usize {
        const self: *MockLinkTransport = @ptrCast(@alignCast(raw));
        if (self.force_io_error) return BusError.IoError;
        if (self.force_timeout) return BusError.Timeout;
        const avail = self.tx_buf.len - self.tx_len;
        if (data.len > avail) return BusError.BufferFull;
        @memcpy(self.tx_buf[self.tx_len .. self.tx_len + data.len], data);
        self.tx_len += data.len;
        if (self.auto_ok_after_flush and self.flushed) {
            self.queueRx("OK\r\n");
        }
        return data.len;
    }

    fn readFn(raw: *anyopaque, out: []u8) BusError!usize {
        const self: *MockLinkTransport = @ptrCast(@alignCast(raw));
        if (self.force_io_error) return BusError.IoError;
        if (self.force_timeout) return BusError.Timeout;
        if (self.rx_pos >= self.rx_len) return 0;
        const avail = self.rx_len - self.rx_pos;
        const n = @min(@min(avail, out.len), self.max_read_chunk);
        @memcpy(out[0..n], self.rx_buf[self.rx_pos .. self.rx_pos + n]);
        self.rx_pos += n;
        return n;
    }

    fn flushFn(raw: *anyopaque) void {
        const self: *MockLinkTransport = @ptrCast(@alignCast(raw));
        self.rx_pos = 0;
        self.rx_len = 0;
        self.flushed = true;
    }
};
