//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding, zero-heap Goodix GT911 5-point I2C capacitive touch controller driver.
//!
//! Features:
//!   - Hardware INT/RST address-strap sequencing (`0x5D` or `0x14`) over `GpioPin` + `Clock`
//!   - Product ID verification (`0x8140` -> `"911*"`) and firmware/resolution metadata read
//!   - 5-point multi-touch frame reading (`0x814E` status + `0x814F` 8-byte point records)
//!   - Mandatory `0x814E` buffer clear on ready frames (and on point-read faults)
//!   - Configurable coordinate transform (swap XY, invert X/Y, clamp to panel bounds)
//!   - Single-touch press/move/release state tracker for simple UI consumers

const std = @import("std");
const bus = @import("bus.zig");

/// Primary 7-bit I2C address (INT held low during RST release).
pub const addr_primary: u7 = 0x5D;
/// Secondary 7-bit I2C address (INT held high during RST release).
pub const addr_secondary: u7 = 0x14;

/// Maximum simultaneous touch points supported by GT911.
pub const max_points: u8 = 5;
/// Wire size of each GT911 touch point record starting at `0x814F`.
pub const point_record_bytes: usize = 8;

/// GT911 16-bit big-endian register addresses.
pub const Reg = struct {
    pub const command: u16 = 0x8040;
    pub const config_version: u16 = 0x8047;
    pub const product_id: u16 = 0x8140; // 4 bytes ASCII ("911\0")
    pub const firmware_version: u16 = 0x8144; // 2 bytes LE
    pub const x_resolution: u16 = 0x8146; // 2 bytes LE
    pub const y_resolution: u16 = 0x8148; // 2 bytes LE
    pub const vendor_id: u16 = 0x814A; // 1 byte
    pub const status: u16 = 0x814E; // bit 7: ready, bits 3:0: point count
    pub const point0: u16 = 0x814F; // 5 x 8-byte point blocks
};

/// Command values for `Reg.command` (`0x8040`).
pub const Command = struct {
    pub const read_coord: u8 = 0x00;
    pub const diff_original: u8 = 0x01;
    pub const soft_reset: u8 = 0x02;
    pub const baseline_update: u8 = 0x03;
    pub const sleep: u8 = 0x05;
};

/// Status register (`0x814E`) bit masks.
pub const StatusBits = struct {
    pub const buffer_ready: u8 = 0x80;
    pub const large_detect: u8 = 0x40;
    pub const point_count_mask: u8 = 0x0F;
    pub const clear_cmd: u8 = 0x00;
};

pub const Error = bus.BusError || bus.GpioError || error{
    InvalidAddress,
    InvalidProductId,
    MissingStrapPins,
};

/// Coordinate mapping applied to raw GT911 touch coordinates.
pub const Transform = struct {
    width: u16 = 1024,
    height: u16 = 600,
    swap_xy: bool = false,
    invert_x: bool = false,
    invert_y: bool = false,
    clamp: bool = true,

    pub const Mapped = struct { x: u16, y: u16 };

    pub fn apply(self: Transform, raw_x: u16, raw_y: u16) Mapped {
        var x = if (self.swap_xy) raw_y else raw_x;
        var y = if (self.swap_xy) raw_x else raw_y;

        if (self.clamp and self.width > 0) {
            x = @min(x, self.width - 1);
        }
        if (self.clamp and self.height > 0) {
            y = @min(y, self.height - 1);
        }
        if (self.invert_x and self.width > 0) {
            const max_x = self.width - 1;
            x = if (x >= max_x) 0 else max_x - x;
        }
        if (self.invert_y and self.height > 0) {
            const max_y = self.height - 1;
            y = if (y >= max_y) 0 else max_y - y;
        }
        return .{ .x = x, .y = y };
    }
};

/// Single decoded GT911 touch contact point.
pub const TouchPoint = struct {
    track_id: u8 = 0,
    x: u16 = 0,
    y: u16 = 0,
    /// Touch contact area/size (16-bit LE from bytes 5..6 of the point record).
    size: u16 = 0,
};

/// Multi-touch frame snapshot (up to 5 simultaneous points).
pub const TouchFrame = struct {
    count: u8 = 0,
    points: [max_points]TouchPoint = @splat(.{}),
    raw_status: u8 = 0,

    pub fn slice(self: *const TouchFrame) []const TouchPoint {
        const n: usize = @min(self.count, max_points);
        return self.points[0..n];
    }
};

/// GT911 identification block read from `0x8140..0x814A`.
pub const ProductInfo = struct {
    product_id: [4]u8 = .{ 0, 0, 0, 0 },
    firmware_version: u16 = 0,
    x_resolution: u16 = 0,
    y_resolution: u16 = 0,
    vendor_id: u8 = 0,
};

/// Single-touch transition event kind.
pub const TouchEventKind = enum(u8) {
    press = 0,
    move = 1,
    release = 2,
};

/// Single-touch press/move/release event emitted by `Gt911.pollSingleTouch()`.
pub const TouchEvent = struct {
    kind: TouchEventKind,
    x: u16,
    y: u16,
    track_id: u8,
    size: u16,
    timestamp_ms: u32,
};

/// GT911 driver configuration.
pub const Config = struct {
    addr: u7 = addr_primary,
    max_points: u8 = max_points,
    transform: Transform = .{},
};

pub fn isValidAddr(addr: u7) bool {
    return addr == addr_primary or addr == addr_secondary;
}

/// Decode one 8-byte GT911 point record `[track_id, x_lo, x_hi, y_lo, y_hi, size_lo, size_hi, rsv]`.
pub fn decodePointRecord(raw: *const [point_record_bytes]u8, transform: Transform) TouchPoint {
    const raw_x = std.mem.readInt(u16, raw[1..3], .little);
    const raw_y = std.mem.readInt(u16, raw[3..5], .little);
    const mapped = transform.apply(raw_x, raw_y);
    return .{
        .track_id = raw[0],
        .x = mapped.x,
        .y = mapped.y,
        .size = std.mem.readInt(u16, raw[5..7], .little),
    };
}

/// Execute the Goodix GT911 INT/RST hardware address-strap sequence.
///
/// Datasheet timing:
///   1. Drive RST low and INT low for >= 10 ms.
///   2. Set INT high for `0x14` or low for `0x5D` and hold >= 1 ms.
///   3. Drive RST high while holding INT steady for >= 6 ms.
///   4. Release INT to input mode (if supported) and wait >= 55 ms for controller boot.
pub fn strapAddress(
    rst_pin: bus.GpioPin,
    int_pin: bus.GpioPin,
    clock: bus.Clock,
    target_addr: u7,
) Error!void {
    if (!isValidAddr(target_addr)) return error.InvalidAddress;

    rst_pin.setDirection(.output) catch |err| switch (err) {
        error.UnsupportedMode => {},
        else => return err,
    };
    int_pin.setDirection(.output) catch |err| switch (err) {
        error.UnsupportedMode => {},
        else => return err,
    };

    try rst_pin.write(.low);
    try int_pin.write(.low);
    clock.delayMs(10);

    const int_level: bus.GpioLevel = if (target_addr == addr_secondary) .high else .low;
    try int_pin.write(int_level);
    clock.delayMs(1);

    try rst_pin.write(.high);
    clock.delayMs(6);

    try int_pin.write(.low);
    int_pin.setDirection(.input) catch |err| switch (err) {
        error.UnsupportedMode => {},
        else => return err,
    };
    clock.delayMs(55);
}

/// Stateful GT911 5-point I2C capacitive touch controller driver.
pub const Gt911 = struct {
    i2c: bus.I2cBus,
    cfg: Config = .{},
    rst_pin: ?bus.GpioPin = null,
    int_pin: ?bus.GpioPin = null,
    clock: ?bus.Clock = null,
    point_cap: u8 = max_points,

    // Single-touch tracking state
    pressed: bool = false,
    last_x: u16 = 0,
    last_y: u16 = 0,
    last_track_id: u8 = 0,
    last_size: u16 = 0,
    poll_errors: u32 = 0,
    frames_ok: u32 = 0,

    pub fn init(i2c: bus.I2cBus, cfg: Config) Error!Gt911 {
        if (!isValidAddr(cfg.addr)) return error.InvalidAddress;
        const cap: u8 = if (cfg.max_points == 0 or cfg.max_points > max_points) max_points else cfg.max_points;
        return .{
            .i2c = i2c,
            .cfg = cfg,
            .point_cap = cap,
        };
    }

    pub fn initWithPins(
        i2c: bus.I2cBus,
        rst_pin: ?bus.GpioPin,
        int_pin: ?bus.GpioPin,
        clock: ?bus.Clock,
        cfg: Config,
    ) Error!Gt911 {
        var drv = try init(i2c, cfg);
        drv.rst_pin = rst_pin;
        drv.int_pin = int_pin;
        drv.clock = clock;
        return drv;
    }

    /// Perform optional hardware address-strap reset, verify Product ID (`0x8140`),
    /// and clear any stale status buffer (`0x814E`).
    pub fn begin(self: *Gt911, perform_strap: bool) Error!ProductInfo {
        if (perform_strap) {
            const rst = self.rst_pin orelse return error.MissingStrapPins;
            const intp = self.int_pin orelse return error.MissingStrapPins;
            const clk = self.clock orelse return error.MissingStrapPins;
            try strapAddress(rst, intp, clk, self.cfg.addr);
        }
        const info = try self.readProductInfo();
        if (!isGt911ProductId(info.product_id)) return error.InvalidProductId;
        try self.clearStatus();
        return info;
    }

    /// Read product ID, firmware version, panel resolution, and vendor ID (`0x8140..0x814A`).
    pub fn readProductInfo(self: *const Gt911) Error!ProductInfo {
        var buf: [11]u8 = undefined;
        try self.i2c.readReg16Addr(self.cfg.addr, Reg.product_id, &buf);
        return .{
            .product_id = buf[0..4].*,
            .firmware_version = std.mem.readInt(u16, buf[4..6], .little),
            .x_resolution = std.mem.readInt(u16, buf[6..8], .little),
            .y_resolution = std.mem.readInt(u16, buf[8..10], .little),
            .vendor_id = buf[10],
        };
    }

    /// Verify that `0x8140` identifies a GT911 controller (`"911"` prefix).
    pub fn verifyProductId(self: *const Gt911) Error![4]u8 {
        var pid: [4]u8 = undefined;
        try self.i2c.readReg16Addr(self.cfg.addr, Reg.product_id, &pid);
        if (!isGt911ProductId(pid)) return error.InvalidProductId;
        return pid;
    }

    /// Read raw GT911 status byte (`0x814E`).
    pub fn readStatus(self: *const Gt911) Error!u8 {
        var st: [1]u8 = undefined;
        try self.i2c.readReg16Addr(self.cfg.addr, Reg.status, &st);
        return st[0];
    }

    /// Clear GT911 buffer-ready status register (`0x814E <- 0x00`).
    pub fn clearStatus(self: *const Gt911) Error!void {
        try self.i2c.writeReg16AddrByte(self.cfg.addr, Reg.status, StatusBits.clear_cmd);
    }

    /// Command the GT911 into low-power sleep mode (`0x8040 <- 0x05`).
    pub fn enterSleep(self: *const Gt911) Error!void {
        try self.i2c.writeReg16AddrByte(self.cfg.addr, Reg.command, Command.sleep);
    }

    /// Read a ready multi-touch frame from `0x814E`/`0x814F` and clear the buffer.
    ///
    /// Returns `null` (without clearing `0x814E`) when `buffer_ready` bit 7 is clear.
    /// When ready with `0` points, clears `0x814E` and returns a frame with `count = 0`.
    /// On a point-block read failure, still attempts to clear `0x814E` before returning error.
    pub fn readFrame(self: *Gt911) Error!?TouchFrame {
        const status = try self.readStatus();
        if ((status & StatusBits.buffer_ready) == 0) {
            return null;
        }

        const count: u8 = @min(status & StatusBits.point_count_mask, self.point_cap);
        var frame = TouchFrame{
            .count = count,
            .raw_status = status,
        };

        if (count > 0) {
            var raw: [max_points * point_record_bytes]u8 = undefined;
            const nbytes = @as(usize, count) * point_record_bytes;
            self.i2c.readReg16Addr(self.cfg.addr, Reg.point0, raw[0..nbytes]) catch |err| {
                self.poll_errors +%= 1;
                self.clearStatus() catch {};
                return err;
            };
            var i: usize = 0;
            while (i < count) : (i += 1) {
                const rec = raw[i * point_record_bytes ..][0..point_record_bytes];
                frame.points[i] = decodePointRecord(rec, self.cfg.transform);
            }
        }

        try self.clearStatus();
        self.frames_ok +%= 1;
        return frame;
    }

    /// Convenience single-touch poller emitting `.press`, `.move`, and `.release` events.
    pub fn pollSingleTouch(self: *Gt911, now_ms: u32) Error!?TouchEvent {
        const maybe_frame = try self.readFrame();
        const frame = maybe_frame orelse return null;

        if (frame.count == 0) {
            if (self.pressed) {
                self.pressed = false;
                return .{
                    .kind = .release,
                    .x = self.last_x,
                    .y = self.last_y,
                    .track_id = self.last_track_id,
                    .size = 0,
                    .timestamp_ms = now_ms,
                };
            }
            return null;
        }

        const pt = frame.points[0];
        const kind: TouchEventKind = if (!self.pressed) .press else .move;
        self.pressed = true;
        self.last_x = pt.x;
        self.last_y = pt.y;
        self.last_track_id = pt.track_id;
        self.last_size = pt.size;
        return .{
            .kind = kind,
            .x = pt.x,
            .y = pt.y,
            .track_id = pt.track_id,
            .size = pt.size,
            .timestamp_ms = now_ms,
        };
    }
};

pub fn isGt911ProductId(pid: [4]u8) bool {
    return pid[0] == '9' and pid[1] == '1' and pid[2] == '1';
}

// ============================================================================
// Host Unit Tests (Mock I2C/GPIO/Clock + Strap Sequence, 5-Point Read, Transform)
// ============================================================================

const MockPin = struct {
    level: bus.GpioLevel = .low,
    dir: bus.GpioDirection = .input,
    events: [16]u8 = @splat(0),
    event_count: usize = 0,

    fn record(self: *MockPin, code: u8) void {
        if (self.event_count < self.events.len) {
            self.events[self.event_count] = code;
            self.event_count += 1;
        }
    }

    fn readFn(ctx: *anyopaque) bus.GpioError!bus.GpioLevel {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        return self.level;
    }
    fn writeFn(ctx: *anyopaque, lvl: bus.GpioLevel) bus.GpioError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        self.level = lvl;
        self.record(if (lvl == .high) 'H' else 'L');
    }
    fn setDirFn(ctx: *anyopaque, dir: bus.GpioDirection) bus.GpioError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        self.dir = dir;
        self.record(if (dir == .output) 'O' else 'I');
    }
    fn pin(self: *MockPin) bus.GpioPin {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &.{ .read = readFn, .write = writeFn, .setDirection = setDirFn },
        };
    }
};

const MockClock = struct {
    now_ms: u64 = 0,
    total_delay_ms: u32 = 0,

    fn nowFn(ctx: *anyopaque) u64 {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        return self.now_ms;
    }
    fn delayFn(ctx: *anyopaque, ms: u32) void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        self.now_ms += ms;
        self.total_delay_ms += ms;
    }
    fn clock(self: *MockClock) bus.Clock {
        return .{ .ctx = @ptrCast(self), .vtable = &.{ .nowMs = nowFn, .delayMs = delayFn } };
    }
};

const MockGt911 = struct {
    expected_addr: u7 = addr_primary,
    info: [11]u8 = .{ '9', '1', '1', 0x00, 0x60, 0x10, 0x00, 0x04, 0x58, 0x02, 0x03 }, // 1024x600, fw 0x1060
    status: u8 = 0,
    points_raw: [max_points * point_record_bytes]u8 = @splat(0),
    clears: u32 = 0,
    last_cmd: u8 = 0,
    fail_points_read: bool = false,
    last_points_len: usize = 0,

    fn setPoint(self: *MockGt911, idx: usize, track_id: u8, x: u16, y: u16, size: u16) void {
        const rec = self.points_raw[idx * point_record_bytes ..][0..point_record_bytes];
        rec[0] = track_id;
        std.mem.writeInt(u16, rec[1..3], x, .little);
        std.mem.writeInt(u16, rec[3..5], y, .little);
        std.mem.writeInt(u16, rec[5..7], size, .little);
        rec[7] = 0;
    }

    fn i2cWrite(ctx: *anyopaque, addr: u7, data: []const u8) bus.BusError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        if (addr != self.expected_addr or data.len < 3) return error.Nack;
        const reg = std.mem.readInt(u16, data[0..2], .big);
        if (reg == Reg.status and data[2] == StatusBits.clear_cmd) {
            self.status = 0;
            self.clears += 1;
            return;
        }
        if (reg == Reg.command) {
            self.last_cmd = data[2];
            return;
        }
        return error.Nack;
    }

    fn i2cRead(_: *anyopaque, _: u7, _: []u8) bus.BusError!void {
        return error.Nack;
    }

    fn i2cWriteRead(ctx: *anyopaque, addr: u7, tx: []const u8, rx: []u8) bus.BusError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        if (addr != self.expected_addr or tx.len != 2) return error.Nack;
        const reg = std.mem.readInt(u16, tx[0..2], .big);
        switch (reg) {
            Reg.product_id => {
                if (rx.len > self.info.len) return error.InvalidLength;
                @memcpy(rx, self.info[0..rx.len]);
            },
            Reg.status => rx[0] = self.status,
            Reg.point0 => {
                if (self.fail_points_read) return error.Timeout;
                if (rx.len > self.points_raw.len) return error.InvalidLength;
                self.last_points_len = rx.len;
                @memcpy(rx, self.points_raw[0..rx.len]);
            },
            else => return error.Nack,
        }
    }

    fn i2c(self: *MockGt911) bus.I2cBus {
        return .{ .ctx = @ptrCast(self), .vtable = &.{ .write = i2cWrite, .read = i2cRead, .writeRead = i2cWriteRead } };
    }
};

test "GT911 address-strap sequence drives INT/RST properly for 0x14 and 0x5D" {
    var rst = MockPin{};
    var intp = MockPin{};
    var clk = MockClock{};
    var dev = MockGt911{ .expected_addr = addr_secondary };

    var drv = try Gt911.initWithPins(dev.i2c(), rst.pin(), intp.pin(), clk.clock(), .{
        .addr = addr_secondary,
    });
    const info = try drv.begin(true);

    try std.testing.expectEqualSlices(u8, "911\x00", &info.product_id);
    try std.testing.expectEqual(@as(u16, 0x1060), info.firmware_version);
    try std.testing.expectEqual(@as(u16, 1024), info.x_resolution);
    try std.testing.expectEqual(@as(u16, 600), info.y_resolution);
    try std.testing.expectEqual(@as(u8, 0x03), info.vendor_id);
    try std.testing.expectEqual(bus.GpioLevel.high, rst.level);
    try std.testing.expectEqual(bus.GpioDirection.input, intp.dir);
    try std.testing.expect(clk.total_delay_ms >= 72);
    // INT sequence: output, low, high (for 0x14), low, input
    try std.testing.expectEqualSlices(u8, "OLHLI", intp.events[0..intp.event_count]);
}

test "GT911 reads 5-point frames, clears status, skips clear when not ready, and clears on error" {
    var dev = MockGt911{};
    var drv = try Gt911.init(dev.i2c(), .{
        .transform = .{ .width = 1024, .height = 600 },
    });

    // Not ready -> null, zero clears
    dev.status = 0x02;
    try std.testing.expectEqual(@as(?TouchFrame, null), try drv.readFrame());
    try std.testing.expectEqual(@as(u32, 0), dev.clears);

    // Ready with 5 points (status reports 7, clamped to 5)
    dev.status = 0x87;
    dev.setPoint(0, 0, 100, 200, 42);
    dev.setPoint(1, 1, 500, 300, 55);
    dev.setPoint(2, 2, 1200, 900, 60); // clamped to 1023, 599
    dev.setPoint(3, 3, 10, 20, 15);
    dev.setPoint(4, 4, 800, 400, 25);

    const frame = (try drv.readFrame()).?;
    try std.testing.expectEqual(@as(u8, 5), frame.count);
    try std.testing.expectEqual(@as(usize, 40), dev.last_points_len);
    try std.testing.expectEqual(@as(u32, 1), dev.clears);
    try std.testing.expectEqual(@as(u16, 100), frame.slice()[0].x);
    try std.testing.expectEqual(@as(u16, 200), frame.slice()[0].y);
    try std.testing.expectEqual(@as(u16, 42), frame.slice()[0].size);
    try std.testing.expectEqual(@as(u16, 1023), frame.slice()[2].x);
    try std.testing.expectEqual(@as(u16, 599), frame.slice()[2].y);

    // Point-read failure still clears 0x814E so GT911 does not wedge INT
    dev.status = 0x81;
    dev.fail_points_read = true;
    try std.testing.expectError(error.Timeout, drv.readFrame());
    try std.testing.expectEqual(@as(u32, 2), dev.clears);
}

test "GT911 coordinate transforms, single-touch lifecycle, sleep, and invalid address/PID checks" {
    try std.testing.expectError(error.InvalidAddress, Gt911.init(undefined, .{ .addr = 0x5C }));

    var dev = MockGt911{};
    dev.info[0] = 'X';
    var bad_drv = try Gt911.init(dev.i2c(), .{});
    try std.testing.expectError(error.InvalidProductId, bad_drv.verifyProductId());
    dev.info[0] = '9';

    var drv = try Gt911.init(dev.i2c(), .{
        .transform = .{
            .width = 800,
            .height = 480,
            .swap_xy = true,
            .invert_x = true,
            .invert_y = true,
        },
    });

    // Press at raw (100, 200) -> swapped (200, 100) -> inverted (599, 379)
    dev.status = 0x81;
    dev.setPoint(0, 3, 100, 200, 33);
    const ev1 = (try drv.pollSingleTouch(10)).?;
    try std.testing.expectEqual(TouchEventKind.press, ev1.kind);
    try std.testing.expectEqual(@as(u16, 599), ev1.x);
    try std.testing.expectEqual(@as(u16, 379), ev1.y);
    try std.testing.expectEqual(@as(u8, 3), ev1.track_id);

    // Move
    dev.status = 0x81;
    dev.setPoint(0, 3, 110, 210, 35);
    const ev2 = (try drv.pollSingleTouch(20)).?;
    try std.testing.expectEqual(TouchEventKind.move, ev2.kind);

    // Release (buffer ready with 0 points)
    dev.status = 0x80;
    const ev3 = (try drv.pollSingleTouch(30)).?;
    try std.testing.expectEqual(TouchEventKind.release, ev3.kind);
    try std.testing.expect(!drv.pressed);

    try drv.enterSleep();
    try std.testing.expectEqual(Command.sleep, dev.last_cmd);
}

test "GT911 address-strap for primary 0x5D keeps INT low and begin(true) requires strap pins" {
    var rst = MockPin{};
    var intp = MockPin{};
    var clk = MockClock{};
    var dev = MockGt911{ .expected_addr = addr_primary };

    var no_pins = try Gt911.init(dev.i2c(), .{});
    try std.testing.expectError(error.MissingStrapPins, no_pins.begin(true));

    var drv = try Gt911.initWithPins(dev.i2c(), rst.pin(), intp.pin(), clk.clock(), .{
        .addr = addr_primary,
    });
    _ = try drv.begin(true);
    // INT sequence for 0x5D: output, low, low (0x5D), low, input
    try std.testing.expectEqualSlices(u8, "OLLLI", intp.events[0..intp.event_count]);
}
