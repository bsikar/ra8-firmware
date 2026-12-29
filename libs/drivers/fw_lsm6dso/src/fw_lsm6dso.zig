//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported public Zig API for `fw_lsm6dso`. The bit-field
//! encoders, sample decoders and FIFO arithmetic live in `internal/root.zig`;
//! this file owns the exported symbols, the caller-owned `fw_lsm6dso_t` and
//! `fw_lsm6dso_bus_t` layouts, the argument guards in their original order
//! and the error mapping.
//!
//! The transport stays a caller-supplied seam (Dependency Inversion): the
//! driver never links against `ra8_i3c_i2c` or `ra8_spi`, so the host suite
//! canned-response mock substitutes exactly as it did under C.

const builtin = @import("builtin");
const std = @import("std");
const implementation = @import("internal/root.zig");

/// Three-axis raw sample (`fw_lsm6dso_xyz_t`).
pub const Xyz = implementation.Xyz;

/// Subset of error this library returns on its own behalf. Transport
/// codes (for example `k_ra8_err_nack`, 0x407) pass through untouched.
pub const Lsm6dsoError = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    not_initialized = 0x10F,
    null_ptr = 0x504,
};

/// Component tag on this library log lines, matching the C `s_lsm6dso_tag`.
const tag = "lsm6dso";

pub const LogErrorFn = *const fn ([*:0]const u8, [*:0]const u8) void;
var test_log_error_hook: ?LogErrorFn = null;

pub fn setTestLogErrorHook(hook: ?LogErrorFn) void {
    if (!builtin.is_test) @compileError("setTestLogErrorHook is test-only");
    test_log_error_hook = hook;
}

pub fn ra8_log_emit_error(log_tag: [*:0]const u8, message: [*:0]const u8) void {
    if (builtin.is_test) {
        if (test_log_error_hook) |hook| hook(log_tag, message);
        return;
    }
    @import("fw_core").log.emitError(log_tag, message);
}

/// `fw_lsm6dso_read_fn_t`.
pub const ReadFn = *const fn (ctx: ?*anyopaque, reg: u8, buf: ?[*]u8, len: u32) u16;
/// `fw_lsm6dso_write_fn_t`.
pub const WriteFn = *const fn (ctx: ?*anyopaque, reg: u8, buf: ?[*]const u8, len: u32) u16;

/// `fw_lsm6dso_bus_t`: the caller-owned transport interface.
pub const Bus = extern struct {
    read_regs: ?ReadFn = null,
    write_regs: ?WriteFn = null,
    ctx: ?*anyopaque = null,
};

/// `fw_lsm6dso_t`: the caller-owned driver instance.
pub const Device = extern struct {
    bus: Bus = .{},
    accel_fs_code: u8 = 0,
    gyro_fs_code: u8 = 0,
    odr_code: u8 = 0,
    initialized: bool = false,
};

comptime {
    const word = @sizeOf(usize);
    // Bus is three pointers, in header order.
    std.debug.assert(@sizeOf(Bus) == word * 3);
    std.debug.assert(@offsetOf(Bus, "read_regs") == 0);
    std.debug.assert(@offsetOf(Bus, "write_regs") == word);
    std.debug.assert(@offsetOf(Bus, "ctx") == word * 2);
    // Device is the bus followed by three enum bytes and the init flag, which
    // all fit inside one trailing pointer-sized slot on host and on Arm.
    std.debug.assert(@sizeOf(Device) == word * 4);
    std.debug.assert(@offsetOf(Device, "bus") == 0);
    std.debug.assert(@offsetOf(Device, "accel_fs_code") == word * 3);
    std.debug.assert(@offsetOf(Device, "gyro_fs_code") == word * 3 + 1);
    std.debug.assert(@offsetOf(Device, "odr_code") == word * 3 + 2);
    std.debug.assert(@offsetOf(Device, "initialized") == word * 3 + 3);
    // The XYZ sample is packed 3 x int16 with no padding.
    std.debug.assert(@sizeOf(Xyz) == 6);
    std.debug.assert(@offsetOf(Xyz, "y") == 2);
    std.debug.assert(@offsetOf(Xyz, "z") == 4);
}

const ok = @backingInt(Lsm6dsoError.ok);

/// Reject a NULL argument with the C log line and error code.
fn rejectNull(message: [:0]const u8) u16 {
    ra8_log_emit_error(tag, message.ptr);
    return @backingInt(Lsm6dsoError.null_ptr);
}

/// Reject a call made before `fw_lsm6dso_init`.
fn rejectUninitialized(message: [:0]const u8) u16 {
    ra8_log_emit_error(tag, message.ptr);
    return @backingInt(Lsm6dsoError.not_initialized);
}

/// Reject an out-of-range enumerator. `RA8_CHECK_RANGE_TAG` logs this exact
/// fixed string rather than a per-call message, so the port keeps it.
fn rejectRange() u16 {
    ra8_log_emit_error(tag, "Range check failed");
    return @backingInt(Lsm6dsoError.invalid_arg);
}

/// Transport read. The seam pointers are non-NULL for any device that came
/// through `fw_lsm6dso_init`; answering `null_ptr` on a hand-built device is
/// a hardening over the C, which dereferenced the slot unconditionally.
fn busRead(dev: *Device, reg: u8, buf: []u8) u16 {
    const read_regs = dev.bus.read_regs orelse {
        return rejectNull("bus: read_regs");
    };
    return read_regs(dev.bus.ctx, reg, buf.ptr, @intCast(buf.len));
}

/// Transport write, with the same hardening as `busRead`.
fn busWrite(dev: *Device, reg: u8, buf: []const u8) u16 {
    const write_regs = dev.bus.write_regs orelse {
        return rejectNull("bus: write_regs");
    };
    return write_regs(dev.bus.ctx, reg, buf.ptr, @intCast(buf.len));
}

/// Read one register byte.
fn readByte(dev: *Device, reg: u8, out: *u8) u16 {
    return busRead(dev, reg, out[0..1]);
}

/// Write one register byte. The value is staged on this frame so the
/// transport may DMA out of it, exactly as the C helper did.
fn writeByte(dev: *Device, reg: u8, value: u8) u16 {
    const staged = [1]u8{value};
    return busWrite(dev, reg, &staged);
}

/// Read-modify-write the ODR nibble [7:4] of a CTRL register.
fn rmwOdr(dev: *Device, reg: u8, odr_bits: u8) u16 {
    var now: u8 = 0;
    const r = readByte(dev, reg, &now);
    if (r != ok) {
        return r;
    }
    return writeByte(dev, reg, implementation.odrMerge(now, odr_bits));
}

/// Bind a transport and reset the cached configuration to the DS12140
/// power-on defaults.
pub fn fw_lsm6dso_init(out_dev: ?*Device, bus: ?*const Bus) u16 {
    const dev = out_dev orelse return rejectNull("init: out_dev");
    const source = bus orelse return rejectNull("init: bus");
    if (source.read_regs == null) {
        return rejectNull("init: bus.read_regs");
    }
    if (source.write_regs == null) {
        return rejectNull("init: bus.write_regs");
    }

    dev.bus = source.*;
    dev.accel_fs_code = 0x00; // k_lsm6dso_xl_fs_2g, sec 9.12 reset default
    dev.gyro_fs_code = implementation.g_fs_250dps; // sec 9.13 reset default
    dev.odr_code = 0x00; // k_lsm6dso_odr_off, sec 9.12 reset default
    dev.initialized = true;
    return ok;
}

/// Read WHO_AM_I (sec 9.11); a genuine part answers 0x6C.
pub fn fw_lsm6dso_who_am_i(dev: ?*Device, out_id: ?*u8) u16 {
    const device = dev orelse return rejectNull("who_am_i: dev");
    const out = out_id orelse return rejectNull("who_am_i: out_id");
    if (!device.initialized) {
        return rejectUninitialized("who_am_i: not initialized");
    }
    return readByte(device, implementation.reg_who_am_i, out);
}

/// Program FS_XL[3:2] of CTRL1_XL, leaving the ODR nibble alone.
pub fn fw_lsm6dso_set_accel_range(dev: ?*Device, fs: u8) u16 {
    const device = dev orelse return rejectNull("set_accel_range: dev");
    if (!device.initialized) {
        return rejectUninitialized("set_accel_range: not initialized");
    }
    if (fs > implementation.xl_fs_cap) {
        return rejectRange();
    }

    var current: u8 = 0;
    const r = readByte(device, implementation.reg_ctrl1_xl, &current);
    if (r != ok) {
        return r;
    }
    const w = writeByte(
        device,
        implementation.reg_ctrl1_xl,
        implementation.accelFsMerge(current, fs),
    );
    if (w != ok) {
        return w;
    }
    device.accel_fs_code = fs;
    return ok;
}

/// Program FS_G[3:2] + FS_125[1] of CTRL2_G, leaving the ODR nibble alone.
pub fn fw_lsm6dso_set_gyro_range(dev: ?*Device, fs: u8) u16 {
    const device = dev orelse return rejectNull("set_gyro_range: dev");
    if (!device.initialized) {
        return rejectUninitialized("set_gyro_range: not initialized");
    }
    if (fs > implementation.g_fs_cap) {
        return rejectRange();
    }

    var current: u8 = 0;
    const r = readByte(device, implementation.reg_ctrl2_g, &current);
    if (r != ok) {
        return r;
    }
    const w = writeByte(
        device,
        implementation.reg_ctrl2_g,
        implementation.gyroFsMerge(current, fs),
    );
    if (w != ok) {
        return w;
    }
    device.gyro_fs_code = fs;
    return ok;
}

/// Program the shared ODR nibble into CTRL1_XL and then CTRL2_G.
pub fn fw_lsm6dso_set_odr(dev: ?*Device, odr: u8) u16 {
    const device = dev orelse return rejectNull("set_odr: dev");
    if (!device.initialized) {
        return rejectUninitialized("set_odr: not initialized");
    }
    if (odr > implementation.odr_cap) {
        return rejectRange();
    }

    const odr_bits = implementation.odrBits(odr);
    const prev_odr_bits = implementation.odrBits(device.odr_code);
    const rxl = rmwOdr(device, implementation.reg_ctrl1_xl, odr_bits);
    if (rxl != ok) {
        return rxl;
    }
    const rg = rmwOdr(device, implementation.reg_ctrl2_g, odr_bits);
    if (rg != ok) {
        _ = rmwOdr(device, implementation.reg_ctrl1_xl, prev_odr_bits);
        return rg;
    }
    device.odr_code = odr;
    return ok;
}

/// Burst six bytes at `reg` and pack them into a caller sample.
fn readXyz(device: *Device, reg: u8, out: *Xyz) u16 {
    var bytes: [6]u8 = @splat(0);
    const r = busRead(device, reg, bytes[0..implementation.xyz_burst_bytes]);
    if (r != ok) {
        return r;
    }
    out.* = implementation.unpackXyz(&bytes);
    return ok;
}

/// Read the latest accelerometer sample (sec 9.35, OUTX_L_A auto-increment).
pub fn fw_lsm6dso_read_accel(dev: ?*Device, out: ?*Xyz) u16 {
    const device = dev orelse return rejectNull("read_accel: dev");
    const sample = out orelse return rejectNull("read_accel: out");
    if (!device.initialized) {
        return rejectUninitialized("read_accel: not initialized");
    }
    return readXyz(device, implementation.reg_outx_l_a, sample);
}

/// Read the latest gyroscope sample (sec 9.29, OUTX_L_G auto-increment).
pub fn fw_lsm6dso_read_gyro(dev: ?*Device, out: ?*Xyz) u16 {
    const device = dev orelse return rejectNull("read_gyro: dev");
    const sample = out orelse return rejectNull("read_gyro: out");
    if (!device.initialized) {
        return rejectUninitialized("read_gyro: not initialized");
    }
    return readXyz(device, implementation.reg_outx_l_g, sample);
}

/// Read the die temperature in centi-degrees Celsius (sec 9.27 / 9.28).
pub fn fw_lsm6dso_read_temp(dev: ?*Device, out_centi_c: ?*i32) u16 {
    const device = dev orelse return rejectNull("read_temp: dev");
    const out = out_centi_c orelse return rejectNull("read_temp: out_centi_c");
    if (!device.initialized) {
        return rejectUninitialized("read_temp: not initialized");
    }

    var bytes: [2]u8 = @splat(0);
    const r = busRead(
        device,
        implementation.reg_out_temp_l,
        bytes[0..implementation.temp_burst_bytes],
    );
    if (r != ok) {
        return r;
    }
    out.* = implementation.tempCentiC(implementation.combineLe(bytes[0], bytes[1]));
    return ok;
}

/// Single validation gate for the FIFO drain, in C guard order.
const FifoArgs = struct {
    device: *Device,
    buffer: [*]u8,
    words: *u32,
};

const FifoCheck = union(enum) {
    ok: FifoArgs,
    err: u16,
};

fn fifoCheckArgs(dev: ?*Device, out_buf: ?[*]u8, max_words: u32, out_words: ?*u32) FifoCheck {
    const device = dev orelse return .{ .err = rejectNull("read_fifo: dev") };
    const buffer = out_buf orelse return .{ .err = rejectNull("read_fifo: out_buf") };
    const words = out_words orelse return .{ .err = rejectNull("read_fifo: out_words") };
    if (!device.initialized) {
        return .{ .err = rejectUninitialized("read_fifo: not initialized") };
    }
    if (max_words == 0) {
        ra8_log_emit_error(tag, "read_fifo: max_words is zero");
        return .{ .err = @backingInt(Lsm6dsoError.invalid_arg) };
    }
    return .{ .ok = .{ .device = device, .buffer = buffer, .words = words } };
}

/// Drain up to `max_words` 7-byte FIFO records (sec 9.44 depth, sec 9.60 data).
pub fn fw_lsm6dso_read_xl_gyro_fifo(
    dev: ?*Device,
    out_buf: ?[*]u8,
    max_words: u32,
    out_words: ?*u32,
) u16 {
    // Set the output count early so callers can rely on it on failure, before
    // any other guard runs. The C did this first too.
    if (out_words) |words| {
        words.* = 0;
    }
    const args = switch (fifoCheckArgs(dev, out_buf, max_words, out_words)) {
        .ok => |a| a,
        .err => |e| return e,
    };
    const device = args.device;
    const buffer = args.buffer;
    const words = args.words;

    var status: [2]u8 = @splat(0);
    const rs = busRead(
        device,
        implementation.reg_fifo_status1,
        status[0..implementation.fifo_status_bytes],
    );
    if (rs != ok) {
        return rs;
    }
    const live = implementation.fifoDepth(status[0], status[1]);
    const to_read = implementation.wordsToRead(live, max_words);
    if (to_read == 0) {
        return ok;
    }
    const rd = busRead(
        device,
        implementation.reg_fifo_data_out,
        buffer[0..implementation.fifoTotalBytes(to_read)],
    );
    if (rd != ok) {
        return rd;
    }
    words.* = to_read;
    return ok;
}

test "init binds the transport and seeds the reset defaults" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    try testing.expect(dev.initialized);
    try testing.expectEqual(@as(u8, 0x00), dev.accel_fs_code);
    try testing.expectEqual(@as(u8, 0x01), dev.gyro_fs_code);
    try testing.expectEqual(@as(u8, 0x00), dev.odr_code);
    try testing.expectEqual(@as(u32, 0), log_fixture.count());
}

test "init rejects a NULL out_dev first" {
    const bus = freshBus();
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_init(null, &bus));
    try lastLogIs("init: out_dev");
}

test "init rejects a NULL bus" {
    var dev: abi.Device = .{};
    _ = freshBus();
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_init(&dev, null));
    try lastLogIs("init: bus");
    try testing.expect(!dev.initialized);
}

test "init rejects a bus with no read callback" {
    var dev: abi.Device = .{};
    var bus = freshBus();
    bus.read_regs = null;
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_init(&dev, &bus));
    try lastLogIs("init: bus.read_regs");
    try testing.expect(!dev.initialized);
}

test "init rejects a bus with no write callback" {
    var dev: abi.Device = .{};
    var bus = freshBus();
    bus.write_regs = null;
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_init(&dev, &bus));
    try lastLogIs("init: bus.write_regs");
    try testing.expect(!dev.initialized);
}

// Identification

test "who_am_i returns the part's 0x6C signature" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x0F] = 0x6C;
    var id: u8 = 0;
    try testing.expectEqual(ok, abi.fw_lsm6dso_who_am_i(&dev, &id));
    try testing.expectEqual(@as(u8, 0x6C), id);
    try testing.expectEqual(@as(u8, 0x0F), mock.last_read_reg);
    try testing.expectEqual(@as(u32, 1), mock.last_read_len);
}

test "who_am_i hands back a wrong signature without judging it" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x0F] = 0xFF;
    var id: u8 = 0;
    try testing.expectEqual(ok, abi.fw_lsm6dso_who_am_i(&dev, &id));
    try testing.expectEqual(@as(u8, 0xFF), id);
}

test "who_am_i rejects a NULL device before the output pointer" {
    _ = freshBus();
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_who_am_i(null, null));
    try lastLogIs("who_am_i: dev");
}

test "who_am_i rejects a NULL output pointer" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_who_am_i(&dev, null));
    try lastLogIs("who_am_i: out_id");
}

test "who_am_i refuses an uninitialized device after the NULL guards" {
    var dev: abi.Device = .{};
    _ = freshBus();
    var id: u8 = 0;
    try testing.expectEqual(err_not_initialized, abi.fw_lsm6dso_who_am_i(&dev, &id));
    try lastLogIs("who_am_i: not initialized");
}

test "who_am_i forwards a transport NAK unchanged" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.read_status = err_nack;
    var id: u8 = 0;
    try testing.expectEqual(err_nack, abi.fw_lsm6dso_who_am_i(&dev, &id));
}

// Configuration: accelerometer full scale

test "set_accel_range programs FS_XL and leaves the ODR nibble alone" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x10] = 0x40; // ODR = 4 pre-seeded
    try testing.expectEqual(ok, abi.fw_lsm6dso_set_accel_range(&dev, 0x02));
    try testing.expectEqual(@as(u8, 0x48), mock.regs[0x10]);
    try testing.expectEqual(@as(u8, 0x10), mock.last_write_reg);
    try testing.expectEqual(@as(u8, 0x02), dev.accel_fs_code);
}

test "set_accel_range accepts the whole 2g..8g range" {
    var dev: abi.Device = .{};
    var fs: u8 = 0;
    while (fs <= 0x03) : (fs += 1) {
        try boundDevice(&dev);
        try testing.expectEqual(ok, abi.fw_lsm6dso_set_accel_range(&dev, fs));
        try testing.expectEqual(fs, dev.accel_fs_code);
        try testing.expectEqual(@as(u8, fs << 2), mock.regs[0x10]);
    }
}

test "set_accel_range rejects a code past 8g and leaves the cache alone" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    try testing.expectEqual(err_invalid_arg, abi.fw_lsm6dso_set_accel_range(&dev, 0x04));
    try lastLogIs("Range check failed");
    try testing.expectEqual(@as(u8, 0x00), dev.accel_fs_code);
    try testing.expectEqual(@as(u32, 0), mock.writes);
}

test "set_accel_range rejects a NULL device" {
    _ = freshBus();
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_set_accel_range(null, 0x01));
    try lastLogIs("set_accel_range: dev");
}

test "set_accel_range checks initialization before the range" {
    var dev: abi.Device = .{};
    _ = freshBus();
    try testing.expectEqual(err_not_initialized, abi.fw_lsm6dso_set_accel_range(&dev, 0xFF));
    try lastLogIs("set_accel_range: not initialized");
}

test "set_accel_range propagates a read fault and writes nothing" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.read_status = err_nack;
    try testing.expectEqual(err_nack, abi.fw_lsm6dso_set_accel_range(&dev, 0x03));
    try testing.expectEqual(@as(u32, 0), mock.writes);
    try testing.expectEqual(@as(u8, 0x00), dev.accel_fs_code);
}

test "set_accel_range propagates a write fault and leaves the cache stale" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.write_status = err_nack;
    mock.fail_write_after = 0;
    try testing.expectEqual(err_nack, abi.fw_lsm6dso_set_accel_range(&dev, 0x03));
    try testing.expectEqual(@as(u8, 0x00), dev.accel_fs_code);
}

// Configuration: gyroscope full scale

test "set_gyro_range selects the narrow 125 dps scale through FS_125" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x11] = 0x50; // ODR = 5 pre-seeded
    try testing.expectEqual(ok, abi.fw_lsm6dso_set_gyro_range(&dev, 0x00));
    try testing.expectEqual(@as(u8, 0x52), mock.regs[0x11]);
    try testing.expectEqual(@as(u8, 0x00), dev.gyro_fs_code);
}

test "set_gyro_range programs FS_G for 2000 dps and clears FS_125" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x11] = 0x02; // FS_125 currently set
    try testing.expectEqual(ok, abi.fw_lsm6dso_set_gyro_range(&dev, 0x04));
    try testing.expectEqual(@as(u8, 0x0C), mock.regs[0x11]);
    try testing.expectEqual(@as(u8, 0x04), dev.gyro_fs_code);
}

test "set_gyro_range rejects a code past 2000 dps" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    try testing.expectEqual(err_invalid_arg, abi.fw_lsm6dso_set_gyro_range(&dev, 0x05));
    try lastLogIs("Range check failed");
    try testing.expectEqual(@as(u32, 0), mock.writes);
}

test "set_gyro_range rejects a NULL device" {
    _ = freshBus();
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_set_gyro_range(null, 0x01));
    try lastLogIs("set_gyro_range: dev");
}

test "set_gyro_range refuses an uninitialized device" {
    var dev: abi.Device = .{};
    _ = freshBus();
    try testing.expectEqual(err_not_initialized, abi.fw_lsm6dso_set_gyro_range(&dev, 0x01));
    try lastLogIs("set_gyro_range: not initialized");
}

test "set_gyro_range propagates a read fault" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.read_status = err_nack;
    try testing.expectEqual(err_nack, abi.fw_lsm6dso_set_gyro_range(&dev, 0x02));
    try testing.expectEqual(@as(u8, 0x01), dev.gyro_fs_code);
}

// Configuration: output data rate

test "set_odr writes the nibble into both control blocks" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x10] = 0x0C; // FS_XL = 8g
    mock.regs[0x11] = 0x02; // FS_125 set
    try testing.expectEqual(ok, abi.fw_lsm6dso_set_odr(&dev, 0x04));
    try testing.expectEqual(@as(u8, 0x4C), mock.regs[0x10]);
    try testing.expectEqual(@as(u8, 0x42), mock.regs[0x11]);
    try testing.expectEqual(@as(u8, 0x04), dev.odr_code);
}

test "set_odr powers the part down without touching the FS fields" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x10] = 0xAC;
    mock.regs[0x11] = 0xAE;
    try testing.expectEqual(ok, abi.fw_lsm6dso_set_odr(&dev, 0x00));
    try testing.expectEqual(@as(u8, 0x0C), mock.regs[0x10]);
    try testing.expectEqual(@as(u8, 0x0E), mock.regs[0x11]);
}

test "set_odr accepts every rate up to 6.66 kHz" {
    var dev: abi.Device = .{};
    var odr: u8 = 0;
    while (odr <= 0x0A) : (odr += 1) {
        try boundDevice(&dev);
        try testing.expectEqual(ok, abi.fw_lsm6dso_set_odr(&dev, odr));
        try testing.expectEqual(@as(u8, odr << 4), mock.regs[0x10]);
        try testing.expectEqual(@as(u8, odr << 4), mock.regs[0x11]);
    }
}

test "set_odr rejects a rate past the top code" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    try testing.expectEqual(err_invalid_arg, abi.fw_lsm6dso_set_odr(&dev, 0x0B));
    try lastLogIs("Range check failed");
    try testing.expectEqual(@as(u32, 0), mock.writes);
}

test "set_odr rejects a NULL device" {
    _ = freshBus();
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_set_odr(null, 0x01));
    try lastLogIs("set_odr: dev");
}

test "set_odr refuses an uninitialized device" {
    var dev: abi.Device = .{};
    _ = freshBus();
    try testing.expectEqual(err_not_initialized, abi.fw_lsm6dso_set_odr(&dev, 0x01));
    try lastLogIs("set_odr: not initialized");
}

test "set_odr stops at the accel block when its write faults" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.write_status = err_nack;
    mock.fail_write_after = 0;
    try testing.expectEqual(err_nack, abi.fw_lsm6dso_set_odr(&dev, 0x06));
    try testing.expectEqual(@as(u32, 1), mock.writes);
    try testing.expectEqual(@as(u8, 0x00), dev.odr_code);
}

test "set_odr leaves the cache stale when the gyro block write faults" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.write_status = err_nack;
    mock.fail_write_after = 1; // let CTRL1_XL through, fail CTRL2_G
    try testing.expectEqual(err_nack, abi.fw_lsm6dso_set_odr(&dev, 0x06));
    try testing.expectEqual(@as(u8, 0x60), mock.regs[0x10]);
    try testing.expectEqual(@as(u8, 0x00), dev.odr_code);
}

// Sample reads

test "read_accel bursts six bytes from OUTX_L_A and combines them" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x28] = 0x34;
    mock.regs[0x29] = 0x12;
    mock.regs[0x2A] = 0xFF;
    mock.regs[0x2B] = 0xFF;
    mock.regs[0x2C] = 0x00;
    mock.regs[0x2D] = 0x80;
    var sample: abi.Xyz = .{ .x = 0, .y = 0, .z = 0 };
    try testing.expectEqual(ok, abi.fw_lsm6dso_read_accel(&dev, &sample));
    try testing.expectEqual(@as(i16, 0x1234), sample.x);
    try testing.expectEqual(@as(i16, -1), sample.y);
    try testing.expectEqual(@as(i16, -32768), sample.z);
    try testing.expectEqual(@as(u8, 0x28), mock.last_read_reg);
    try testing.expectEqual(@as(u32, 6), mock.last_read_len);
}

test "read_gyro bursts from OUTX_L_G instead" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x22] = 0x01;
    mock.regs[0x23] = 0x00;
    var sample: abi.Xyz = .{ .x = 0, .y = 0, .z = 0 };
    try testing.expectEqual(ok, abi.fw_lsm6dso_read_gyro(&dev, &sample));
    try testing.expectEqual(@as(i16, 1), sample.x);
    try testing.expectEqual(@as(u8, 0x22), mock.last_read_reg);
}

test "read_accel rejects a NULL device before the sample pointer" {
    _ = freshBus();
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_read_accel(null, null));
    try lastLogIs("read_accel: dev");
}

test "read_accel rejects a NULL sample pointer" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_read_accel(&dev, null));
    try lastLogIs("read_accel: out");
}

test "read_gyro refuses an uninitialized device" {
    var dev: abi.Device = .{};
    _ = freshBus();
    var sample: abi.Xyz = .{ .x = 0, .y = 0, .z = 0 };
    try testing.expectEqual(err_not_initialized, abi.fw_lsm6dso_read_gyro(&dev, &sample));
    try lastLogIs("read_gyro: not initialized");
}

test "a bus fault leaves the caller's sample untouched" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.read_status = err_nack;
    var sample: abi.Xyz = .{ .x = 7, .y = 8, .z = 9 };
    try testing.expectEqual(err_nack, abi.fw_lsm6dso_read_accel(&dev, &sample));
    try testing.expectEqual(@as(i16, 7), sample.x);
    try testing.expectEqual(@as(i16, 8), sample.y);
    try testing.expectEqual(@as(i16, 9), sample.z);
}

test "read_temp converts the raw die sample into centi-degrees" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x20] = 0x00;
    mock.regs[0x21] = 0x01; // raw 256 -> +26.00 C
    var centi: i32 = 0;
    try testing.expectEqual(ok, abi.fw_lsm6dso_read_temp(&dev, &centi));
    try testing.expectEqual(@as(i32, 2600), centi);
    try testing.expectEqual(@as(u8, 0x20), mock.last_read_reg);
    try testing.expectEqual(@as(u32, 2), mock.last_read_len);
}

test "read_temp handles a sample below the zero offset" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x20] = 0x00;
    mock.regs[0x21] = 0xFF; // raw -256 -> +24.00 C
    var centi: i32 = 0;
    try testing.expectEqual(ok, abi.fw_lsm6dso_read_temp(&dev, &centi));
    try testing.expectEqual(@as(i32, 2400), centi);
}

test "read_temp rejects a NULL output pointer" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_read_temp(&dev, null));
    try lastLogIs("read_temp: out_centi_c");
}

test "read_temp forwards a transport fault" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.read_status = err_nack;
    var centi: i32 = 123;
    try testing.expectEqual(err_nack, abi.fw_lsm6dso_read_temp(&dev, &centi));
    try testing.expectEqual(@as(i32, 123), centi);
}

// FIFO drain

test "read_fifo drains the live depth and reports the word count" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x3A] = 0x03; // three words live
    mock.regs[0x3B] = 0x00;
    mock.regs[0x78] = 0xAA;
    var buffer: [64]u8 = @splat(0);
    var words: u32 = 0xFFFF;
    try testing.expectEqual(ok, abi.fw_lsm6dso_read_xl_gyro_fifo(&dev, &buffer, 8, &words));
    try testing.expectEqual(@as(u32, 3), words);
    try testing.expectEqual(@as(u8, 0x78), mock.last_read_reg);
    try testing.expectEqual(@as(u32, 21), mock.last_read_len); // 3 words * 7 bytes
    try testing.expectEqual(@as(u8, 0xAA), buffer[0]);
}

test "read_fifo clamps a deep FIFO to the caller's cap" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.regs[0x3A] = 0xFF;
    mock.regs[0x3B] = 0x03; // 1023 words live
    var buffer: [64]u8 = @splat(0);
    var words: u32 = 0;
    try testing.expectEqual(ok, abi.fw_lsm6dso_read_xl_gyro_fifo(&dev, &buffer, 4, &words));
    try testing.expectEqual(@as(u32, 4), words);
    try testing.expectEqual(@as(u32, 28), mock.last_read_len);
}

test "read_fifo on an empty FIFO succeeds with zero words and no data read" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    var buffer: [64]u8 = @splat(0);
    var words: u32 = 9;
    try testing.expectEqual(ok, abi.fw_lsm6dso_read_xl_gyro_fifo(&dev, &buffer, 8, &words));
    try testing.expectEqual(@as(u32, 0), words);
    try testing.expectEqual(@as(u8, 0x3A), mock.last_read_reg); // status only
}

test "read_fifo zeroes the caller's count before any guard runs" {
    _ = freshBus();
    var words: u32 = 42;
    try testing.expectEqual(
        err_null_ptr,
        abi.fw_lsm6dso_read_xl_gyro_fifo(null, null, 8, &words),
    );
    try testing.expectEqual(@as(u32, 0), words);
    try lastLogIs("read_fifo: dev");
}

test "read_fifo rejects a NULL buffer after the device" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    var words: u32 = 0;
    try testing.expectEqual(
        err_null_ptr,
        abi.fw_lsm6dso_read_xl_gyro_fifo(&dev, null, 8, &words),
    );
    try lastLogIs("read_fifo: out_buf");
}

test "read_fifo rejects a NULL count pointer" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    var buffer: [8]u8 = @splat(0);
    try testing.expectEqual(
        err_null_ptr,
        abi.fw_lsm6dso_read_xl_gyro_fifo(&dev, &buffer, 8, null),
    );
    try lastLogIs("read_fifo: out_words");
}

test "read_fifo refuses an uninitialized device after the NULL guards" {
    var dev: abi.Device = .{};
    _ = freshBus();
    var buffer: [8]u8 = @splat(0);
    var words: u32 = 0;
    try testing.expectEqual(
        err_not_initialized,
        abi.fw_lsm6dso_read_xl_gyro_fifo(&dev, &buffer, 8, &words),
    );
    try lastLogIs("read_fifo: not initialized");
}

test "read_fifo rejects a zero word cap last" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    var buffer: [8]u8 = @splat(0);
    var words: u32 = 0;
    try testing.expectEqual(
        err_invalid_arg,
        abi.fw_lsm6dso_read_xl_gyro_fifo(&dev, &buffer, 0, &words),
    );
    try lastLogIs("read_fifo: max_words is zero");
    try testing.expectEqual(@as(u32, 0), mock.reads);
}

test "read_fifo propagates a status-read fault with the count still zero" {
    var dev: abi.Device = .{};
    try boundDevice(&dev);
    mock.read_status = err_nack;
    var buffer: [8]u8 = @splat(0);
    var words: u32 = 5;
    try testing.expectEqual(
        err_nack,
        abi.fw_lsm6dso_read_xl_gyro_fifo(&dev, &buffer, 1, &words),
    );
    try testing.expectEqual(@as(u32, 0), words);
}

// Hardening beyond the C: a hand-built device with no transport

test "a device with a NULL read seam answers null_ptr instead of trapping" {
    _ = freshBus();
    var dev: abi.Device = .{};
    dev.initialized = true;
    var id: u8 = 0;
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_who_am_i(&dev, &id));
    try lastLogIs("bus: read_regs");
}

test "a device with a NULL write seam answers null_ptr instead of trapping" {
    _ = freshBus();
    var dev: abi.Device = .{};
    dev.initialized = true;
    dev.bus.read_regs = &mockRead;
    try testing.expectEqual(err_null_ptr, abi.fw_lsm6dso_set_accel_range(&dev, 0x01));
    try lastLogIs("bus: write_regs");
}

const abi = @This();
const log_fixture = struct {
    var log_count: u32 = 0;
    var log_last: [*:0]const u8 = "";
    fn emit(tag_text: [*:0]const u8, message_text: [*:0]const u8) void {
        _ = tag_text;
        log_count += 1;
        log_last = message_text;
    }
    fn reset() void {
        log_count = 0;
        log_last = "";
        setTestLogErrorHook(emit);
    }
    fn count() u32 {
        return log_count;
    }
    fn last() [*:0]const u8 {
        return log_last;
    }
};
const testing = std.testing;

const err_invalid_arg: u16 = 0x103;
const err_not_initialized: u16 = 0x10F;
const err_nack: u16 = 0x407;
const err_null_ptr: u16 = 0x504;

// Log sink: the real build links libs/core/fw_core; here the test
// binary substitutes its own recorder at the same link-time seam.

fn lastLogIs(expected: []const u8) !void {
    try testing.expectEqualStrings(expected, std.mem.span(log_fixture.last()));
}

// Mock transport over a flat register file.

const Mock = struct {
    regs: [256]u8 = @splat(0),
    read_status: u16 = ok,
    write_status: u16 = ok,
    fail_write_after: u32 = 0xFFFF_FFFF,
    reads: u32 = 0,
    writes: u32 = 0,
    last_read_reg: u8 = 0,
    last_read_len: u32 = 0,
    last_write_reg: u8 = 0,
    last_write_value: u8 = 0,
};

var mock: Mock = .{};

fn mockRead(ctx: ?*anyopaque, reg: u8, buf: ?[*]u8, len: u32) u16 {
    _ = ctx;
    mock.reads += 1;
    mock.last_read_reg = reg;
    mock.last_read_len = len;
    if (mock.read_status != ok) {
        return mock.read_status;
    }
    const out = buf orelse return err_null_ptr;
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        out[i] = mock.regs[(@as(u32, reg) + i) & 0xFF];
    }
    return ok;
}

fn mockWrite(ctx: ?*anyopaque, reg: u8, buf: ?[*]const u8, len: u32) u16 {
    _ = ctx;
    mock.writes += 1;
    mock.last_write_reg = reg;
    const source = buf orelse return err_null_ptr;
    mock.last_write_value = source[0];
    if (mock.write_status != ok and mock.writes > mock.fail_write_after) {
        return mock.write_status;
    }
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        mock.regs[(@as(u32, reg) + i) & 0xFF] = source[i];
    }
    return ok;
}

fn freshBus() abi.Bus {
    mock = .{};
    log_fixture.reset();
    return .{ .read_regs = &mockRead, .write_regs = &mockWrite, .ctx = null };
}

/// A device bound to the mock, as `fw_lsm6dso_init` leaves it.
fn boundDevice(dev: *abi.Device) !void {
    const bus = freshBus();
    try testing.expectEqual(ok, abi.fw_lsm6dso_init(dev, &bus));
}

// Lifecycle
