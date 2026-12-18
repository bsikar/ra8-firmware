//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SMBus 3.2 protocol layer over an injected I2C bus (RA8FW-621). The bus
//! is a `Bus` value with write/read/transfer/logError methods so host tests
//! can stand in for the C ra8_i2c_bus_ops_t binder.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_size: u16 = 0x105;
pub const not_initialized: u16 = 0x10F;
pub const crc_mismatch: u16 = 0x405;
pub const null_ptr: u16 = 0x504;

pub const pec_poly: u8 = 0x07;
pub const pec_init: u8 = 0x00;
const alert_addr_7b: u8 = 0x0C;
pub const frame_bytes = 258;
const rx_bytes = 257;

const rw_write: u1 = 0;
const rw_read: u1 = 1;

/// SMBALERT# callback: (ctx, responding 7-bit address, status bit).
pub const AlertFn = *const fn (ctx: ?*anyopaque, target_7b: u8, status: u8) callconv(.c) void;

/// One CRC-8 (poly 0x07) step over byte `b`.
pub fn pecUpdate(crc: u8, b: u8) u8 {
    var c = crc ^ b;
    for (0..8) |_| {
        c = if ((c & 0x80) != 0) (c << 1) ^ pec_poly else c << 1;
    }
    return c;
}

/// PEC over a whole buffer; an empty buffer yields the initial value.
pub fn pec(data: []const u8) u8 {
    var c = pec_init;
    for (data) |b| c = pecUpdate(c, b);
    return c;
}

/// Wire address byte for a 7-bit target and R/W bit.
fn addrByte(target_7b: u8, rw: u1) u8 {
    return @truncate((@as(u32, target_7b) << 1) | rw);
}

fn pecOver(start: u8, bytes: []const u8) u8 {
    var c = start;
    for (bytes) |b| c = pecUpdate(c, b);
    return c;
}

pub fn Smbus(comptime Bus: type) type {
    return struct {
        const Self = @This();

        initialized: bool = false,
        bus: Bus = undefined,
        pec_enabled: bool = false,
        alert_fn: ?AlertFn = null,
        alert_ctx: ?*anyopaque = null,

        pub fn init(s: *Self, bus: Bus, pec_enabled: bool) u16 {
            s.* = .{ .initialized = true, .bus = bus, .pec_enabled = pec_enabled };
            return ok;
        }

        pub fn deinit(s: *Self) u16 {
            if (!s.initialized) return not_initialized;
            s.initialized = false;
            s.alert_fn = null;
            s.alert_ctx = null;
            return ok;
        }

        fn writeFrame(s: *Self, target_7b: u8, frame: []u8, n: usize) u16 {
            var len = n;
            if (s.pec_enabled) {
                frame[len] = pecOver(pecUpdate(pec_init, addrByte(target_7b, rw_write)), frame[0..len]);
                len += 1;
            }
            return s.bus.write(target_7b, frame[0..len], true);
        }

        pub fn sendByte(s: *Self, target_7b: u8, data: u8) u16 {
            if (!s.initialized) return not_initialized;
            var buf = [2]u8{ data, 0 };
            return s.writeFrame(target_7b, &buf, 1);
        }

        pub fn receiveByte(s: *Self, target_7b: u8, out: *u8) u16 {
            if (!s.initialized) return not_initialized;
            var buf = [2]u8{ 0, 0 };
            const len: usize = if (s.pec_enabled) 2 else 1;
            const err = s.bus.read(target_7b, buf[0..len]);
            if (err != ok) return err;
            if (s.pec_enabled) {
                const c = pecUpdate(pecUpdate(pec_init, addrByte(target_7b, rw_read)), buf[0]);
                if (c != buf[1]) {
                    s.bus.logError("receive_byte: PEC mismatch");
                    return crc_mismatch;
                }
            }
            out.* = buf[0];
            return ok;
        }

        pub fn writeByteData(s: *Self, target_7b: u8, cmd: u8, data: u8) u16 {
            if (!s.initialized) return not_initialized;
            var buf = [3]u8{ cmd, data, 0 };
            return s.writeFrame(target_7b, &buf, 2);
        }

        /// PEC over [addr W] [cmd] [addr R] then `tail`.
        fn readPec(target_7b: u8, cmd: u8, tail: []const u8) u8 {
            const head = [3]u8{ addrByte(target_7b, rw_write), cmd, addrByte(target_7b, rw_read) };
            return pecOver(pec(&head), tail);
        }

        pub fn readByteData(s: *Self, target_7b: u8, cmd: u8, out: *u8) u16 {
            if (!s.initialized) return not_initialized;
            var rx = [2]u8{ 0, 0 };
            const len: usize = if (s.pec_enabled) 2 else 1;
            const err = s.bus.transfer(target_7b, &[1]u8{cmd}, rx[0..len]);
            if (err != ok) return err;
            if (s.pec_enabled and readPec(target_7b, cmd, rx[0..1]) != rx[1]) {
                s.bus.logError("read_byte_data: PEC mismatch");
                return crc_mismatch;
            }
            out.* = rx[0];
            return ok;
        }

        pub fn blockWrite(s: *Self, target_7b: u8, cmd: u8, data: ?[*]const u8, len: u8) u16 {
            if (!s.initialized) return not_initialized;
            if (len == 0) return invalid_arg;
            const src = data orelse {
                s.bus.logError("block_write: data");
                return null_ptr;
            };
            var frame: [frame_bytes]u8 = undefined;
            frame[0] = cmd;
            frame[1] = len;
            @memcpy(frame[2 .. 2 + @as(usize, len)], src[0..len]);
            return s.writeFrame(target_7b, &frame, 2 + @as(usize, len));
        }

        pub fn blockRead(s: *Self, target_7b: u8, cmd: u8, buf: [*]u8, cap: u8, out_len: *u8) u16 {
            if (!s.initialized) return not_initialized;
            if (cap == 0) return invalid_arg;
            var rx: [rx_bytes]u8 = @splat(0);
            const want = @as(usize, cap) + 1 + @as(usize, @intFromBool(s.pec_enabled));
            const err = s.bus.transfer(target_7b, &[1]u8{cmd}, rx[0..want]);
            if (err != ok) return err;
            const count = rx[0];
            out_len.* = count;
            if (count > cap) return invalid_size;
            @memcpy(buf[0..count], rx[1 .. 1 + @as(usize, count)]);
            if (s.pec_enabled) {
                const c = readPec(target_7b, cmd, rx[0 .. 1 + @as(usize, count)]);
                if (c != rx[1 + @as(usize, count)]) {
                    s.bus.logError("block_read: PEC mismatch");
                    return crc_mismatch;
                }
            }
            return ok;
        }

        pub fn alertRegister(s: *Self, f: ?AlertFn, ctx: ?*anyopaque) u16 {
            if (!s.initialized) return not_initialized;
            s.alert_fn = f;
            s.alert_ctx = ctx;
            return ok;
        }

        pub fn alertDispatch(s: *Self) u16 {
            if (!s.initialized) return not_initialized;
            var ara = [1]u8{0};
            const err = s.bus.read(alert_addr_7b, &ara);
            if (err != ok) return err;
            if (s.alert_fn) |f| f(s.alert_ctx, ara[0] >> 1, ara[0] & 1);
            return ok;
        }
    };
}

// --- tests ---

const std = @import("std");
const sm = @This();

const Fake = struct {
    wrote: [sm.frame_bytes]u8 = undefined,
    wrote_len: usize = 0,
    wrote_addr: u8 = 0,
    wrote_stop: bool = false,
    cmd: ?u8 = null,
    rx: [sm.rx_bytes]u8 = @splat(0),
    rd_len: usize = 0,
    rd_addr: u8 = 0,
    ret: u16 = 0,
    errs: u8 = 0,

    pub fn write(f: *Fake, addr: u8, data: []const u8, stop: bool) u16 {
        f.wrote_addr = addr;
        f.wrote_stop = stop;
        f.wrote_len = data.len;
        @memcpy(f.wrote[0..data.len], data);
        return f.ret;
    }
    pub fn read(f: *Fake, addr: u8, data: []u8) u16 {
        f.rd_addr = addr;
        f.rd_len = data.len;
        @memcpy(data, f.rx[0..data.len]);
        return f.ret;
    }
    pub fn transfer(f: *Fake, addr: u8, wr: []const u8, rd: []u8) u16 {
        f.cmd = wr[0];
        return f.read(addr, rd);
    }
    pub fn logError(f: *Fake, _: [*:0]const u8) void {
        f.errs += 1;
    }
};

const Dev = sm.Smbus(*Fake);

fn ready(f: *Fake, use_pec: bool) Dev {
    var d: Dev = .{};
    _ = d.init(f, use_pec);
    return d;
}

test "pec matches the CRC-8 check value and an empty buffer gives zero" {
    try std.testing.expectEqual(@as(u8, 0xF4), sm.pec("123456789"));
    try std.testing.expectEqual(@as(u8, 0), sm.pec(""));
    try std.testing.expectEqual(@as(u8, 0xA1), sm.addrByte(0x50, 1));
}

test "every call before init reports not initialized" {
    var d: Dev = .{};
    var b: u8 = 0;
    var buf: [4]u8 = undefined;
    const ni = sm.not_initialized;
    try std.testing.expectEqual(ni, d.deinit());
    try std.testing.expectEqual(ni, d.sendByte(1, 2));
    try std.testing.expectEqual(ni, d.receiveByte(1, &b));
    try std.testing.expectEqual(ni, d.writeByteData(1, 2, 3));
    try std.testing.expectEqual(ni, d.readByteData(1, 2, &b));
    try std.testing.expectEqual(ni, d.blockWrite(1, 2, null, 0));
    try std.testing.expectEqual(ni, d.blockRead(1, 2, &buf, 0, &b));
    try std.testing.expectEqual(ni, d.alertRegister(null, null));
    try std.testing.expectEqual(ni, d.alertDispatch());
}

test "send byte and write byte data frame with and without PEC" {
    var f: Fake = .{};
    var d = ready(&f, false);
    try std.testing.expectEqual(sm.ok, d.sendByte(0x50, 0xAB));
    try std.testing.expectEqualSlices(u8, &.{0xAB}, f.wrote[0..f.wrote_len]);
    try std.testing.expect(f.wrote_stop);
    d = ready(&f, true);
    try std.testing.expectEqual(sm.ok, d.writeByteData(0x50, 0x10, 0x20));
    const want = sm.pec(&.{ 0xA0, 0x10, 0x20 });
    try std.testing.expectEqualSlices(u8, &.{ 0x10, 0x20, want }, f.wrote[0..f.wrote_len]);
    _ = d.sendByte(0x50, 0x7);
    try std.testing.expectEqualSlices(u8, &.{ 0x7, sm.pec(&.{ 0xA0, 0x7 }) }, f.wrote[0..f.wrote_len]);
}

test "receive byte checks PEC and leaves out alone on mismatch" {
    var f: Fake = .{};
    var d = ready(&f, true);
    var out: u8 = 0x55;
    f.rx[0] = 0x42;
    f.rx[1] = sm.pec(&.{ 0xA1, 0x42 });
    try std.testing.expectEqual(sm.ok, d.receiveByte(0x50, &out));
    try std.testing.expectEqual(@as(u8, 0x42), out);
    try std.testing.expectEqual(@as(usize, 2), f.rd_len);
    f.rx[1] ^= 1;
    out = 0x55;
    try std.testing.expectEqual(sm.crc_mismatch, d.receiveByte(0x50, &out));
    try std.testing.expectEqual(@as(u8, 0x55), out);
    try std.testing.expectEqual(@as(u8, 1), f.errs);
    f.ret = 0x203;
    try std.testing.expectEqual(@as(u16, 0x203), d.receiveByte(0x50, &out));
}

test "read byte data PEC covers write addr, cmd, read addr and data" {
    var f: Fake = .{};
    var d = ready(&f, true);
    var out: u8 = 0;
    f.rx[0] = 0x99;
    f.rx[1] = sm.pec(&.{ 0xA0, 0x0D, 0xA1, 0x99 });
    try std.testing.expectEqual(sm.ok, d.readByteData(0x50, 0x0D, &out));
    try std.testing.expectEqual(@as(u8, 0x99), out);
    try std.testing.expectEqual(@as(?u8, 0x0D), f.cmd);
    f.rx[1] ^= 0x80;
    try std.testing.expectEqual(sm.crc_mismatch, d.readByteData(0x50, 0x0D, &out));
    d = ready(&f, false);
    _ = d.readByteData(0x50, 0x0D, &out);
    try std.testing.expectEqual(@as(usize, 1), f.rd_len);
}

test "block write checks len before data and frames cmd, count, data, PEC" {
    var f: Fake = .{};
    var d = ready(&f, true);
    try std.testing.expectEqual(sm.invalid_arg, d.blockWrite(0x50, 1, null, 0));
    try std.testing.expectEqual(sm.null_ptr, d.blockWrite(0x50, 1, null, 2));
    const data = [_]u8{ 0xDE, 0xAD };
    try std.testing.expectEqual(sm.ok, d.blockWrite(0x50, 0x22, &data, 2));
    const want = sm.pec(&.{ 0xA0, 0x22, 2, 0xDE, 0xAD });
    try std.testing.expectEqualSlices(u8, &.{ 0x22, 2, 0xDE, 0xAD, want }, f.wrote[0..f.wrote_len]);
}

test "block write carries the full 255-byte payload" {
    var f: Fake = .{};
    var d = ready(&f, true);
    const data: [255]u8 = @splat(0x5A);
    try std.testing.expectEqual(sm.ok, d.blockWrite(0x50, 1, &data, 255));
    try std.testing.expectEqual(@as(usize, sm.frame_bytes), f.wrote_len);
}

test "block read sets out_len before the cap check" {
    var f: Fake = .{};
    var d = ready(&f, false);
    var buf: [2]u8 = .{ 0, 0 };
    var n: u8 = 0;
    try std.testing.expectEqual(sm.invalid_arg, d.blockRead(0x50, 1, &buf, 0, &n));
    f.rx[0] = 3;
    try std.testing.expectEqual(sm.invalid_size, d.blockRead(0x50, 1, &buf, 2, &n));
    try std.testing.expectEqual(@as(u8, 3), n);
    try std.testing.expectEqual(@as(usize, 3), f.rd_len);
}

test "block read copies data and checks PEC" {
    var f: Fake = .{};
    var d = ready(&f, true);
    var buf: [4]u8 = .{ 0, 0, 0, 0 };
    var n: u8 = 0;
    f.rx[0] = 2;
    f.rx[1] = 0x11;
    f.rx[2] = 0x22;
    f.rx[3] = sm.pec(&.{ 0xA0, 0x30, 0xA1, 2, 0x11, 0x22 });
    try std.testing.expectEqual(sm.ok, d.blockRead(0x50, 0x30, &buf, 4, &n));
    try std.testing.expectEqualSlices(u8, &.{ 0x11, 0x22 }, buf[0..n]);
    try std.testing.expectEqual(@as(usize, 6), f.rd_len);
    f.rx[3] ^= 1;
    try std.testing.expectEqual(sm.crc_mismatch, d.blockRead(0x50, 0x30, &buf, 4, &n));
}

var seen_addr: u8 = 0;
var seen_status: u8 = 0;
fn onAlert(_: ?*anyopaque, addr: u8, status: u8) callconv(.c) void {
    seen_addr = addr;
    seen_status = status;
}

test "alert dispatch reads the ARA and splits address and status" {
    var f: Fake = .{};
    var d = ready(&f, false);
    f.rx[0] = 0xA1;
    try std.testing.expectEqual(sm.ok, d.alertDispatch());
    try std.testing.expectEqual(sm.alert_addr_7b, f.rd_addr);
    try std.testing.expectEqual(sm.ok, d.alertRegister(&onAlert, null));
    try std.testing.expectEqual(sm.ok, d.alertDispatch());
    try std.testing.expectEqual(@as(u8, 0x50), seen_addr);
    try std.testing.expectEqual(@as(u8, 1), seen_status);
    f.ret = 0x203;
    try std.testing.expectEqual(@as(u16, 0x203), d.alertDispatch());
    try std.testing.expectEqual(sm.ok, d.deinit());
    try std.testing.expect(d.alert_fn == null);
    try std.testing.expectEqual(sm.not_initialized, d.deinit());
}
