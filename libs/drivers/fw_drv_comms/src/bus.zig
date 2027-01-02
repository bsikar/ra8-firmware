//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical freestanding hardware bus traits (`LinkTransport` / `UartBus`,
//! `SpiBus`, `GpioPin`, `Clock`, `BlockIo`, `BlockDeviceBlockIo`) re-exported
//! from `fw_if.drv_bus`, plus `ra8_io.BlockDevice` / `UartBus` adapter helpers
//! and deterministic zero-heap mocks for host testing.

const std = @import("std");
const fw_if = @import("fw_if");
const drv_bus = fw_if.drv_bus;

pub const BusError = drv_bus.BlockIoError;
pub const UartError = drv_bus.UartError;
pub const UartBus = drv_bus.UartBus;
/// Byte-stream transport for SPI-framed or UART AT link to ESP32-C6.
pub const LinkTransport = drv_bus.UartBus;
pub const SpiBus = drv_bus.SpiBus;
pub const SpiError = drv_bus.SpiError;
pub const GpioPin = drv_bus.GpioPin;
pub const GpioLevel = drv_bus.GpioLevel;
pub const GpioError = drv_bus.GpioError;
pub const Clock = drv_bus.Clock;
pub const SECTOR_SIZE: usize = drv_bus.SECTOR_SIZE;
pub const BlockIo = drv_bus.BlockIo;
pub const BlockDeviceBlockIo = drv_bus.BlockDeviceBlockIo;

/// Adapt any `fw_if.BlockDevice` (e.g. `ra8_io` SDHI/RAM/MRAM/XSPI block device)
/// into `fw_drv_comms.BlockIo` with zero dynamic allocation.
pub fn fromBlockDevice(bd: fw_if.BlockDevice) BlockDeviceBlockIo {
    return BlockDeviceBlockIo.init(bd);
}

/// Adapt a legacy C-ABI `fw_if.blockdev.Device` handle into `BlockDeviceBlockIo`.
pub fn fromAbiBlockDevice(dev: *const fw_if.blockdev.Device) fw_if.Error!BlockDeviceBlockIo {
    return BlockDeviceBlockIo.init(try fw_if.BlockDevice.fromAbi(dev));
}

/// Identity adapter confirming `ra8_io.drv_bus_adapters.SciUartBus` / `drv_bus.UartBus`
/// plugs directly into `Esp32C6` without wrapper glue.
pub fn fromUartBus(uart: drv_bus.UartBus) LinkTransport {
    return uart;
}

// ---------------------------------------------------------------------------
// Deterministic Zero-Heap Mocks (for host tests & EIL simulation)
// ---------------------------------------------------------------------------

pub const MockGpioPin = struct {
    high: bool = false,
    transitions: u32 = 0,

    pub fn pin(self: *MockGpioPin) GpioPin {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable: GpioPin.VTable = .{
        .read = readFn,
        .write = writeFn,
    };

    fn writeFn(raw: *anyopaque, level: GpioLevel) GpioError!void {
        const self: *MockGpioPin = @ptrCast(@alignCast(raw));
        const high = level == .high;
        if (self.high != high) {
            self.high = high;
            self.transitions += 1;
        }
    }

    fn readFn(raw: *anyopaque) GpioError!GpioLevel {
        const self: *MockGpioPin = @ptrCast(@alignCast(raw));
        return GpioLevel.fromBool(self.high);
    }
};

pub const MockClock = struct {
    now_ms: u64 = 0,
    slept_ms: u64 = 0,

    pub fn clock(self: *MockClock) Clock {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable: Clock.VTable = .{
        .nowMs = nowFn,
        .delayMs = delayFn,
    };

    fn nowFn(raw: *anyopaque) u64 {
        const self: *MockClock = @ptrCast(@alignCast(raw));
        return self.now_ms;
    }

    fn delayFn(raw: *anyopaque, ms: u32) void {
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
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable: LinkTransport.VTable = .{
        .write = writeFn,
        .read = readFn,
        .flush = flushFn,
    };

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

    fn writeFn(raw: *anyopaque, data: []const u8) UartError!usize {
        const self: *MockLinkTransport = @ptrCast(@alignCast(raw));
        if (self.force_io_error) return error.IoError;
        if (self.force_timeout) return error.Timeout;
        const avail = self.tx_buf.len - self.tx_len;
        if (data.len > avail) return error.BufferFull;
        @memcpy(self.tx_buf[self.tx_len .. self.tx_len + data.len], data);
        self.tx_len += data.len;
        if (self.auto_ok_after_flush and self.flushed) {
            self.queueRx("OK\r\n");
        }
        return data.len;
    }

    fn readFn(raw: *anyopaque, out: []u8) UartError!usize {
        const self: *MockLinkTransport = @ptrCast(@alignCast(raw));
        if (self.force_io_error) return error.IoError;
        if (self.force_timeout) return error.Timeout;
        if (self.rx_pos >= self.rx_len) return 0;
        const avail = self.rx_len - self.rx_pos;
        const n = @min(@min(avail, out.len), self.max_read_chunk);
        @memcpy(out[0..n], self.rx_buf[self.rx_pos .. self.rx_pos + n]);
        self.rx_pos += n;
        return n;
    }

    fn flushFn(raw: *anyopaque) UartError!void {
        const self: *MockLinkTransport = @ptrCast(@alignCast(raw));
        self.rx_pos = 0;
        self.rx_len = 0;
        self.flushed = true;
    }
};

test "fromBlockDevice bridges fw_if.BlockDevice cleanly into fw_drv_comms.BlockIo" {
    const RamDisk = struct {
        sectors: [4 * SECTOR_SIZE]u8 = @splat(0),
        pub fn read(self: *@This(), lba: u32, count: u32, dst: []u8) fw_if.Error!void {
            if (lba + count > 4) return error.OutOfRange;
            const s = @as(usize, lba) * SECTOR_SIZE;
            const l = @as(usize, count) * SECTOR_SIZE;
            @memcpy(dst[0..l], self.sectors[s .. s + l]);
        }
        pub fn write(self: *@This(), lba: u32, count: u32, src: []const u8) fw_if.Error!void {
            if (lba + count > 4) return error.OutOfRange;
            const s = @as(usize, lba) * SECTOR_SIZE;
            const l = @as(usize, count) * SECTOR_SIZE;
            @memcpy(self.sectors[s .. s + l], src[0..l]);
        }
        pub fn getCaps(_: *@This()) fw_if.Error!fw_if.blockdev.Caps {
            return .{
                .block_count = 4096,
                .erase_unit_blocks = 1,
                .program_size_bytes = SECTOR_SIZE,
                .logical_block_bytes = SECTOR_SIZE,
            };
        }
    };
    var ram: RamDisk = .{};
    var adapter = fromBlockDevice(fw_if.BlockDevice.init(&ram));
    const bio = adapter.blockIo();
    try std.testing.expect(bio.isCardInserted(bio.ptr));
    var tx: [SECTOR_SIZE]u8 = @splat(0xA5);
    var rx: [SECTOR_SIZE]u8 = @splat(0);
    try bio.writeSector(bio.ptr, 2, &tx);
    try bio.readSector(bio.ptr, 2, &rx);
    try std.testing.expectEqualSlices(u8, &tx, &rx);
}
