//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for `fw_ov5640`. The register map,
//! the VGA scene table and the status decode arithmetic live in
//! `internal/root.zig`; this file owns the exported symbols, the caller-owned
//! `fw_ov5640_t` and `fw_ov5640_bus_t` layouts, the argument guards in their
//! original order and the `ra8_err_t` mapping.
//!
//! The SCCB transport and the millisecond delay stay caller-supplied seams
//! (Dependency Inversion), so this library links against no RA8 peripheral and
//! the host suite's register-file mock substitutes exactly as it did under C.

const builtin = @import("builtin");
const std = @import("std");
const core = @import("internal/root.zig");

/// `fw_ov5640_jpeg_status_t`.
pub const JpegStatus = core.JpegStatus;

/// Subset of `ra8_err_t` this library returns on its own behalf. Transport
/// codes (for example `k_ra8_err_nack`, 0x407) pass through untouched.
pub const Ov5640Error = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    not_found = 0x106,
    not_supported = 0x107,
    not_initialized = 0x10F,
    null_ptr = 0x504,
};

const ok: u16 = @backingInt(Ov5640Error.ok);

/// Component tag on this library's log lines, matching the C's call sites.
const tag = "ov5640";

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

/// `fw_ov5640_read_fn_t`.
pub const ReadFn = *const fn (ctx: ?*anyopaque, address: u8, reg: u16, out_value: ?*u8) u16;
/// `fw_ov5640_write_fn_t`.
pub const WriteFn = *const fn (ctx: ?*anyopaque, address: u8, reg: u16, value: u8) u16;
/// `fw_ov5640_delay_fn_t`.
pub const DelayFn = *const fn (ctx: ?*anyopaque, milliseconds: u32) void;

/// `fw_ov5640_bus_t`: the caller-owned transport and timing interface.
pub const Bus = extern struct {
    read_reg: ?ReadFn = null,
    write_reg: ?WriteFn = null,
    delay_ms: ?DelayFn = null,
    ctx: ?*anyopaque = null,
};

/// `fw_ov5640_t`: the caller-owned sensor instance.
pub const Device = extern struct {
    bus: Bus = .{},
    address: u8 = 0,
    initialized: bool = false,
};

comptime {
    const word = @sizeOf(usize);
    // The JPEG status snapshot is part of the public C ABI; pin its exact
    // field layout here at the adapter boundary as well as in the core model.
    std.debug.assert(@sizeOf(JpegStatus) == 16);
    std.debug.assert(@alignOf(JpegStatus) == 4);
    std.debug.assert(@offsetOf(JpegStatus, "encoded_bytes") == 0);
    std.debug.assert(@offsetOf(JpegStatus, "compression_width") == 4);
    std.debug.assert(@offsetOf(JpegStatus, "compression_height") == 6);
    std.debug.assert(@offsetOf(JpegStatus, "jpeg_ctrl01") == 8);
    std.debug.assert(@offsetOf(JpegStatus, "vfifo_ctrl00") == 9);
    std.debug.assert(@offsetOf(JpegStatus, "href_minimum_blanking") == 10);
    std.debug.assert(@offsetOf(JpegStatus, "fifo_overflow") == 11);
    std.debug.assert(@offsetOf(JpegStatus, "input_is_yuv422") == 12);
    std.debug.assert(@offsetOf(JpegStatus, "header_output") == 13);
    std.debug.assert(@offsetOf(JpegStatus, "compression_enabled") == 14);
    // Bus is four pointers, in header order.
    std.debug.assert(@sizeOf(Bus) == word * 4);
    std.debug.assert(@offsetOf(Bus, "read_reg") == 0);
    std.debug.assert(@offsetOf(Bus, "write_reg") == word);
    std.debug.assert(@offsetOf(Bus, "delay_ms") == word * 2);
    std.debug.assert(@offsetOf(Bus, "ctx") == word * 3);
    // Device is the bus followed by two bytes, which share one trailing
    // pointer-sized slot on both the host and 32-bit Arm.
    std.debug.assert(@sizeOf(Device) == word * 5);
    std.debug.assert(@offsetOf(Device, "bus") == 0);
    std.debug.assert(@offsetOf(Device, "address") == word * 4);
    std.debug.assert(@offsetOf(Device, "initialized") == word * 4 + 1);
}

/// Log a rejected `nullptr` argument with the same tag and message the C emitted.
fn logNull(message: [:0]const u8) u16 {
    ra8_log_emit_error(tag, message.ptr);
    return @backingInt(Ov5640Error.null_ptr);
}

/// Read one register through the bound transport, with the seam guards the
/// public entry point applies.
fn readRegister(device: *Device, register: u16, out_value: *u8) u16 {
    const read_fn = device.bus.read_reg orelse {
        ra8_log_emit_error(tag, "read");
        return @backingInt(Ov5640Error.null_ptr);
    };
    return read_fn(device.bus.ctx, device.address, register, out_value);
}

/// Write one register through the bound transport.
fn writeRegister(device: *Device, register: u16, value: u8) u16 {
    const write_fn = device.bus.write_reg orelse {
        ra8_log_emit_error(tag, "write");
        return @backingInt(Ov5640Error.null_ptr);
    };
    return write_fn(device.bus.ctx, device.address, register, value);
}

/// Ask the injected callback for a settle delay.
fn waitMilliseconds(device: *Device, milliseconds: u32) void {
    if (device.bus.delay_ms) |delay_fn| {
        delay_fn(device.bus.ctx, milliseconds);
    }
}

/// Read-modify-write one register, preserving the bits outside `mask`.
fn updateBits(device: *Device, register: u16, mask: u8, value: u8) u16 {
    var current: u8 = 0;
    const read_status = readRegister(device, register, &current);
    if (read_status != ok) {
        return read_status;
    }
    return writeRegister(device, register, core.mergeBits(current, mask, value));
}

/// Verify a bounded set of masked register expectations.
fn verify(device: *Device, expectations: []const core.RegExpect) u16 {
    for (expectations) |expectation| {
        var actual: u8 = 0;
        const status = readRegister(device, expectation.reg, &actual);
        if (status != ok) {
            return status;
        }
        if (!core.expectationMatches(actual, expectation)) {
            return @backingInt(Ov5640Error.invalid_arg);
        }
    }
    return ok;
}

/// Read and combine the two chip-ID bytes at the selected address.
fn readChipId(device: *Device, out_id: *u16) u16 {
    var hi: u8 = 0;
    var lo: u8 = 0;
    var status = readRegister(device, core.reg.chip_id_hi, &hi);
    if (status == ok) {
        status = readRegister(device, core.reg.chip_id_lo, &lo);
    }
    if (status == ok) {
        out_id.* = core.combineId(hi, lo);
    }
    return status;
}

/// Program the board-qualified VGA base table, applying the MCU-reset delay
/// at the row that holds it.
fn writeVgaBase(device: *Device) u16 {
    for (core.vga_uyvy) |row| {
        const status = writeRegister(device, row.reg, row.val);
        if (status != ok) {
            return status;
        }
        if (core.needsMcuResetDelay(row.reg)) {
            waitMilliseconds(device, core.delay.mcu_reset_ms);
        }
    }
    return ok;
}

/// Apply the JPEG overlay to the VGA base scene.
fn configureJpeg(device: *Device) u16 {
    for (core.jpeg_writes) |row| {
        const status = writeRegister(device, row.reg, row.val);
        if (status != ok) {
            return status;
        }
    }
    var status = updateBits(
        device,
        core.reg.polarity_ctrl00,
        core.val.jpeg_sync_polarity_mask,
        core.val.jpeg_sync_polarity,
    );
    if (status == ok) {
        status = updateBits(
            device,
            core.reg.timing_tc_reg21,
            core.val.jpeg_enable_mask,
            core.val.jpeg_enable_mask,
        );
    }
    if (status == ok) {
        status = updateBits(device, core.reg.system_reset02, core.val.jpeg_reset_mask, 0);
    }
    if (status == ok) {
        status = updateBits(
            device,
            core.reg.clock_enable02,
            core.val.jpeg_clock_mask,
            core.val.jpeg_clock_mask,
        );
    }
    if (status == ok) {
        status = writeRegister(device, core.reg.system_reset00, core.val.mcu_reset_hold);
    }
    return status;
}

/// Read every register of one JPEG status snapshot, in the C's fixed order.
fn readJpegStatus(device: *Device, raw: *core.JpegStatusRaw) u16 {
    const order = [_]struct { reg: u16, field: *u8 }{
        .{ .reg = core.reg.jpeg_length_hi, .field = &raw.length_hi },
        .{ .reg = core.reg.jpeg_length_mid, .field = &raw.length_mid },
        .{ .reg = core.reg.jpeg_length_lo, .field = &raw.length_lo },
        .{ .reg = core.reg.jfifo_overflow, .field = &raw.overflow },
        .{ .reg = core.reg.jpeg_ctrl00, .field = &raw.jpeg_input },
        .{ .reg = core.reg.jpeg_ctrl01, .field = &raw.jpeg_ctrl01 },
        .{ .reg = core.reg.jpeg_ctrl04, .field = &raw.jpeg_header },
        .{ .reg = core.reg.vfifo_ctrl00, .field = &raw.vfifo_ctrl00 },
        .{ .reg = core.reg.compression_w_hi, .field = &raw.width_hi },
        .{ .reg = core.reg.compression_w_lo, .field = &raw.width_lo },
        .{ .reg = core.reg.compression_h_hi, .field = &raw.height_hi },
        .{ .reg = core.reg.compression_h_lo, .field = &raw.height_lo },
        .{ .reg = core.reg.href_minimum, .field = &raw.href_minimum },
        .{ .reg = core.reg.timing_tc_reg21, .field = &raw.timing_ctrl21 },
    };
    for (order) |entry| {
        const status = readRegister(device, entry.reg, entry.field);
        if (status != ok) {
            return status;
        }
    }
    return ok;
}

/// `fw_ov5640_init`: bind a transport without touching the sensor.
pub fn fw_ov5640_init(dev: ?*Device, bus: ?*const Bus) u16 {
    const device = dev orelse return logNull("init");
    const source = bus orelse return logNull("init");
    if (source.read_reg == null) return logNull("init");
    if (source.write_reg == null) return logNull("init");
    if (source.delay_ms == null) return logNull("init");
    device.* = .{
        .bus = source.*,
        .address = core.addresses[0],
        .initialized = true,
    };
    return ok;
}

/// `fw_ov5640_read_reg`: one SCCB read at the selected address.
pub fn fw_ov5640_read_reg(dev: ?*Device, reg: u16, out_value: ?*u8) u16 {
    const device = dev orelse return logNull("read");
    const out = out_value orelse return logNull("read");
    if (!device.initialized) {
        return @backingInt(Ov5640Error.not_initialized);
    }
    return readRegister(device, reg, out);
}

/// `fw_ov5640_write_reg`: one SCCB write at the selected address.
pub fn fw_ov5640_write_reg(dev: ?*Device, reg: u16, value: u8) u16 {
    const device = dev orelse return logNull("write");
    if (!device.initialized) {
        return @backingInt(Ov5640Error.not_initialized);
    }
    return writeRegister(device, reg, value);
}

/// `fw_ov5640_probe`: try both legal addresses and verify the chip ID.
pub fn fw_ov5640_probe(dev: ?*Device, out_id: ?*u16) u16 {
    const device = dev orelse return logNull("probe");
    const reported = out_id orelse return logNull("probe");
    if (!device.initialized) {
        return @backingInt(Ov5640Error.not_initialized);
    }
    reported.* = 0;
    for (core.addresses) |address| {
        device.address = address;
        var id: u16 = 0;
        if ((readChipId(device, &id) == ok) and (id == core.chip_id)) {
            reported.* = id;
            return ok;
        }
        reported.* = id;
    }
    device.address = core.addresses[0];
    return @backingInt(Ov5640Error.not_found);
}

/// `fw_ov5640_configure`: reset, program one validated mode, verify it.
pub fn fw_ov5640_configure(dev: ?*Device, mode: u8) u16 {
    const device = dev orelse return logNull("configure");
    if (!device.initialized) {
        return @backingInt(Ov5640Error.not_initialized);
    }
    if (!core.modeSupported(mode)) {
        return @backingInt(Ov5640Error.not_supported);
    }
    waitMilliseconds(device, core.delay.reset_guard_ms);
    var status = writeRegister(device, core.reg.sw_reset, core.val.sw_reset_hold);
    if (status != ok) {
        return status;
    }
    waitMilliseconds(device, core.delay.reset_guard_ms);
    status = writeVgaBase(device);
    if (status != ok) {
        return status;
    }
    if (core.verifiesJpeg(mode)) {
        status = configureJpeg(device);
        if (status != ok) {
            return status;
        }
    }
    waitMilliseconds(device, core.delay.cfg_settle_ms);
    status = verify(device, &core.uyvy_expect);
    if ((status != ok) or !core.verifiesJpeg(mode)) {
        return status;
    }
    return verify(device, &core.jpeg_expect);
}

/// `fw_ov5640_set_jpeg_quantization_scale`: program CTRL07 bits [5:0].
pub fn fw_ov5640_set_jpeg_quantization_scale(dev: ?*Device, quant_scale: u8) u16 {
    const device = dev orelse return logNull("jpeg_quality");
    if (!device.initialized) {
        return @backingInt(Ov5640Error.not_initialized);
    }
    if (!core.quantScaleValid(quant_scale)) {
        return @backingInt(Ov5640Error.invalid_arg);
    }
    return updateBits(device, core.reg.jpeg_quality, core.val.jpeg_quant_scale_mask, quant_scale);
}

/// `fw_ov5640_jpeg_status_get`: snapshot the JPEG pipeline registers.
pub fn fw_ov5640_jpeg_status_get(dev: ?*Device, out_status: ?*JpegStatus) u16 {
    const device = dev orelse return logNull("jpeg_status");
    const destination = out_status orelse return logNull("jpeg_status");
    // The C zeroes the snapshot before the state guard runs.
    destination.* = .{};
    if (!device.initialized) {
        return @backingInt(Ov5640Error.not_initialized);
    }
    var raw: core.JpegStatusRaw = .{};
    const status = readJpegStatus(device, &raw);
    if (status != ok) {
        return status;
    }
    destination.* = core.decodeJpegStatus(raw);
    return ok;
}

/// `fw_ov5640_stream_set`: enter software standby or resume streaming.
pub fn fw_ov5640_stream_set(dev: ?*Device, enabled: u8) u16 {
    // The C rejected a null device here with a bare comparison, emitting no
    // log line, unlike every other entry point. Kept verbatim.
    const device = dev orelse return @backingInt(Ov5640Error.null_ptr);
    if (!device.initialized) {
        return @backingInt(Ov5640Error.not_initialized);
    }
    const status = writeRegister(device, core.reg.sw_reset, core.streamValue(enabled != 0));
    if (status == ok) {
        waitMilliseconds(device, core.delay.stream_settle_ms);
    }
    return status;
}

test "init rejects a null device and logs the init guard" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    log_count = 0;
    const bus = freshBus();
    try testing.expectEqual(null_ptr, abi.fw_ov5640_init(null, &bus));
    try testing.expectEqual(@as(u32, 1), log_count);
    try testing.expect(lastTagIs("ov5640"));
    try testing.expect(lastMessageIs("init"));
}

test "init rejects a null bus" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    log_count = 0;
    var device: abi.Device = .{};
    try testing.expectEqual(null_ptr, abi.fw_ov5640_init(&device, null));
    try testing.expectEqual(@as(u32, 1), log_count);
    try testing.expect(lastMessageIs("init"));
}

test "init rejects each missing transport callback in header order" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{};
    var bus = freshBus();

    bus.read_reg = null;
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_init(&device, &bus));
    try testing.expectEqual(@as(u32, 1), log_count);

    bus = freshBus();
    bus.write_reg = null;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_init(&device, &bus));

    bus = freshBus();
    bus.delay_ms = null;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_init(&device, &bus));
    try testing.expect(!device.initialized);
}

test "init copies the transport, selects the primary address and performs no io" {
    setTestLogErrorHook(mockLogEmitError);
    const device = freshDevice();
    try testing.expect(device.initialized);
    try testing.expectEqual(@as(u8, 0x3C), device.address);
    try testing.expectEqual(@as(u32, 0), mock.read_count);
    try testing.expectEqual(@as(u32, 0), mock.write_count);
    try testing.expectEqual(@as(u32, 0), mock.delay_count);
}

test "read_reg rejects a null device then a null destination" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var value: u8 = 0;
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_read_reg(null, 0x300A, &value));
    try testing.expect(lastMessageIs("read"));

    var device = freshDevice();
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_read_reg(&device, 0x300A, null));
    try testing.expectEqual(@as(u32, 1), log_count);
    try testing.expect(lastMessageIs("read"));
}

test "read_reg answers not_initialized before touching the transport" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{ .bus = freshBus() };
    var value: u8 = 0;
    try testing.expectEqual(not_initialized, abi.fw_ov5640_read_reg(&device, 0x300A, &value));
    try testing.expectEqual(@as(u32, 0), mock.read_count);
}

test "read_reg returns the register byte through the bound transport" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.regs[0x4407] = 0x0C;
    var value: u8 = 0;
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_read_reg(&device, 0x4407, &value));
    try testing.expectEqual(@as(u8, 0x0C), value);
    try testing.expectEqual(@as(u32, 1), mock.read_count);
}

test "read_reg propagates a transport error verbatim" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.forced_read_error = nack;
    var value: u8 = 0;
    try testing.expectEqual(nack, abi.fw_ov5640_read_reg(&device, 0x4407, &value));
}

test "write_reg rejects a null device and logs the write guard" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_write_reg(null, 0x4407, 0x01));
    try testing.expectEqual(@as(u32, 1), log_count);
    try testing.expect(lastMessageIs("write"));
}

test "write_reg checks the init state before the transport" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{ .bus = freshBus() };
    try testing.expectEqual(not_initialized, abi.fw_ov5640_write_reg(&device, 0x4407, 0x01));
    try testing.expectEqual(@as(u32, 0), mock.write_count);
}

test "write_reg reaches the register file at the selected address" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_write_reg(&device, 0x4407, 0x2A));
    try testing.expectEqual(@as(u8, 0x2A), mock.regs[0x4407]);
    try testing.expectEqual(@as(u8, 0x3C), mock.writes[0].address);
}

test "probe rejects a null device then a null id" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var id: u16 = 0;
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_probe(null, &id));
    try testing.expect(lastMessageIs("probe"));

    var device = freshDevice();
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_probe(&device, null));
    try testing.expectEqual(@as(u32, 1), log_count);
}

test "probe requires an initialized device" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{ .bus = freshBus() };
    var id: u16 = 0;
    try testing.expectEqual(not_initialized, abi.fw_ov5640_probe(&device, &id));
    try testing.expectEqual(@as(u32, 0), mock.read_count);
}

test "probe finds the sensor at the primary address" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    var id: u16 = 0;
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_probe(&device, &id));
    try testing.expectEqual(@as(u16, 0x5640), id);
    try testing.expectEqual(@as(u8, 0x3C), device.address);
    try testing.expectEqual(@as(u32, 2), mock.read_count);
}

test "probe falls through to the secondary address and keeps it" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.primary_present = false;
    mock.secondary_present = true;
    var id: u16 = 0;
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_probe(&device, &id));
    try testing.expectEqual(@as(u16, 0x5640), id);
    try testing.expectEqual(@as(u8, 0x3D), device.address);
}

test "probe reports not_found and restores the primary address" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.primary_present = false;
    mock.secondary_present = false;
    var id: u16 = 0;
    try testing.expectEqual(not_found, abi.fw_ov5640_probe(&device, &id));
    try testing.expectEqual(@as(u16, 0), id);
    try testing.expectEqual(@as(u8, 0x3C), device.address);
}

test "probe reports the last id it read when both addresses answer wrongly" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.secondary_present = true;
    mock.regs[0x300A] = 0x26;
    mock.regs[0x300B] = 0x45;
    var id: u16 = 0;
    try testing.expectEqual(not_found, abi.fw_ov5640_probe(&device, &id));
    try testing.expectEqual(@as(u16, 0x2645), id);
    try testing.expectEqual(@as(u32, 4), mock.read_count);
}

test "probe clears the reported id when the last address does not answer" {
    setTestLogErrorHook(mockLogEmitError);
    // Verbatim C behaviour: each attempt overwrites the reported id, and a
    // failed chip-ID read leaves its local zero, so a wrong id found at the
    // primary address is clobbered by the silent secondary.
    var device = freshDevice();
    mock.secondary_present = false;
    mock.regs[0x300A] = 0x26;
    mock.regs[0x300B] = 0x45;
    var id: u16 = 0xFFFF;
    try testing.expectEqual(not_found, abi.fw_ov5640_probe(&device, &id));
    try testing.expectEqual(@as(u16, 0), id);
}

test "configure rejects a null device and an unsupported mode" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_configure(null, 0));
    try testing.expect(lastMessageIs("configure"));

    var device = freshDevice();
    try testing.expectEqual(not_supported, abi.fw_ov5640_configure(&device, 2));
    try testing.expectEqual(@as(u32, 0), mock.write_count);
    try testing.expectEqual(@as(u32, 0), mock.delay_count);
}

test "configure checks the init state before the mode" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{ .bus = freshBus() };
    try testing.expectEqual(not_initialized, abi.fw_ov5640_configure(&device, 7));
}

test "configure uyvy writes the base table with the documented delays" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_configure(&device, 0));
    // One software-reset write plus every base-table row.
    try testing.expectEqual(@as(u32, 272), mock.write_count);
    try testing.expectEqual(@as(u8, 0x82), mock.writes[0].value);
    try testing.expectEqual(@as(u16, 0x3008), mock.writes[0].reg);
    // Two reset guards, the MCU-reset settle and the configuration settle.
    try testing.expectEqual(@as(u32, 4), mock.delay_count);
    try testing.expectEqual(@as(u32, 100), mock.delays[0]);
    try testing.expectEqual(@as(u32, 100), mock.delays[1]);
    try testing.expectEqual(@as(u32, 10), mock.delays[2]);
    try testing.expectEqual(@as(u32, 500), mock.delays[3]);
}

test "configure uyvy leaves the sensor in the verified yuyv scene" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_configure(&device, 0));
    try testing.expectEqual(@as(u8, 0x30), mock.regs[0x4300]);
    try testing.expectEqual(@as(u8, 0x00), mock.regs[0x501F]);
    try testing.expectEqual(@as(u8, 0x00), mock.regs[0x503D]);
}

test "configure uyvy fails when a verified register reads back corrupt" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.corrupt_read = true;
    mock.corrupt_reg = 0x4300;
    mock.corrupt_value = 0x00;
    try testing.expectEqual(invalid_arg, abi.fw_ov5640_configure(&device, 0));
}

test "configure jpeg programs the overlay and holds the mcu reset" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_configure(&device, 1));
    try testing.expectEqual(@as(u8, 0x0C), mock.regs[0x4407] & 0x3F);
    try testing.expectEqual(@as(u8, 0x02), mock.regs[0x4713] & 0x07);
    try testing.expectEqual(@as(u8, 0x20), mock.regs[0x3821] & 0x20);
    try testing.expectEqual(@as(u8, 0x00), mock.regs[0x3002] & 0x1C);
    try testing.expectEqual(@as(u8, 0x28), mock.regs[0x3006] & 0x28);
    try testing.expectEqual(@as(u8, 0x01), mock.regs[0x4740] & 0x03);
    try testing.expectEqual(@as(u8, 0x20), mock.regs[0x3000]);
}

test "configure jpeg fails when the first software reset write nacks" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.fail_write_at = 0;
    try testing.expectEqual(nack, abi.fw_ov5640_configure(&device, 1));
    try testing.expectEqual(@as(u32, 1), mock.delay_count);
}

test "configure propagates a base-table write fault in uyvy mode" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.fail_write_at = 5;
    try testing.expectEqual(nack, abi.fw_ov5640_configure(&device, 0));
}

test "configure propagates a read fault raised during verification" {
    setTestLogErrorHook(mockLogEmitError);
    const device_init = freshDevice();
    var device = device_init;
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_configure(&device, 0));
    mock.forced_read_error = nack;
    try testing.expectEqual(nack, abi.fw_ov5640_configure(&device, 0));
}

test "quantization scale rejects a null device and logs jpeg_quality" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_set_jpeg_quantization_scale(null, 0x10));
    try testing.expectEqual(@as(u32, 1), log_count);
    try testing.expect(lastMessageIs("jpeg_quality"));
}

test "quantization scale checks the init state before the range" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{ .bus = freshBus() };
    try testing.expectEqual(not_initialized, abi.fw_ov5640_set_jpeg_quantization_scale(&device, 0xFF));
}

test "quantization scale rejects a value above the field" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    try testing.expectEqual(invalid_arg, abi.fw_ov5640_set_jpeg_quantization_scale(&device, 0x40));
    try testing.expectEqual(@as(u32, 0), mock.write_count);
}

test "quantization scale merges into ctrl07 and keeps the unrelated bits" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.regs[0x4407] = 0xC0;
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_set_jpeg_quantization_scale(&device, 0x3F));
    try testing.expectEqual(@as(u8, 0xFF), mock.regs[0x4407]);
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_set_jpeg_quantization_scale(&device, 0x00));
    try testing.expectEqual(@as(u8, 0xC0), mock.regs[0x4407]);
}

test "quantization scale propagates a read fault from the merge" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.forced_read_error = nack;
    try testing.expectEqual(nack, abi.fw_ov5640_set_jpeg_quantization_scale(&device, 0x10));
}

test "jpeg status rejects a null device then a null destination" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var status: abi.JpegStatus = .{};
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_jpeg_status_get(null, &status));
    try testing.expect(lastMessageIs("jpeg_status"));

    var device = freshDevice();
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_jpeg_status_get(&device, null));
    try testing.expectEqual(@as(u32, 1), log_count);
}

test "jpeg status zeroes the snapshot before reporting not_initialized" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{ .bus = freshBus() };
    var status: abi.JpegStatus = .{ .encoded_bytes = 0xDEAD, .fifo_overflow = true };
    try testing.expectEqual(not_initialized, abi.fw_ov5640_jpeg_status_get(&device, &status));
    try testing.expectEqual(@as(u32, 0), status.encoded_bytes);
    try testing.expect(!status.fifo_overflow);
}

test "jpeg status decodes every register it read" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.regs[0x4414] = 0x01;
    mock.regs[0x4415] = 0x23;
    mock.regs[0x4416] = 0x45;
    mock.regs[0x4417] = 0x01;
    mock.regs[0x4400] = 0x81;
    mock.regs[0x4401] = 0x5A;
    mock.regs[0x4404] = 0x24;
    mock.regs[0x4600] = 0xA5;
    mock.regs[0x4602] = 0x02;
    mock.regs[0x4603] = 0x80;
    mock.regs[0x4604] = 0x01;
    mock.regs[0x4605] = 0xE0;
    mock.regs[0x471F] = 0x3C;
    mock.regs[0x3821] = 0x21;

    var status: abi.JpegStatus = .{};
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_jpeg_status_get(&device, &status));
    try testing.expectEqual(@as(u32, 0x012345), status.encoded_bytes);
    try testing.expectEqual(@as(u16, 640), status.compression_width);
    try testing.expectEqual(@as(u16, 480), status.compression_height);
    try testing.expectEqual(@as(u8, 0x5A), status.jpeg_ctrl01);
    try testing.expectEqual(@as(u8, 0xA5), status.vfifo_ctrl00);
    try testing.expectEqual(@as(u8, 0x3C), status.href_minimum_blanking);
    try testing.expect(status.fifo_overflow);
    try testing.expect(status.input_is_yuv422);
    try testing.expect(status.header_output);
    try testing.expect(status.compression_enabled);
    // Fourteen registers, read once each, in one fixed order.
    try testing.expectEqual(@as(u32, 14), mock.read_count);
}

test "jpeg status stops at the first transport fault" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.forced_read_error = nack;
    var status: abi.JpegStatus = .{};
    try testing.expectEqual(nack, abi.fw_ov5640_jpeg_status_get(&device, &status));
    try testing.expectEqual(@as(u32, 1), mock.read_count);
    try testing.expectEqual(@as(u32, 0), status.encoded_bytes);
}

test "stream_set rejects a null device without logging" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_stream_set(null, 1));
    try testing.expectEqual(@as(u32, 0), log_count);
}

test "stream_set requires an initialized device" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{ .bus = freshBus() };
    try testing.expectEqual(not_initialized, abi.fw_ov5640_stream_set(&device, 1));
    try testing.expectEqual(@as(u32, 0), mock.write_count);
}

test "stream_set writes wake or standby and waits for the transition" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_stream_set(&device, 1));
    try testing.expectEqual(@as(u8, 0x02), mock.regs[0x3008]);
    try testing.expectEqual(@as(u32, 1), mock.delay_count);
    try testing.expectEqual(@as(u32, 5), mock.delays[0]);

    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_stream_set(&device, 0));
    try testing.expectEqual(@as(u8, 0x42), mock.regs[0x3008]);
    try testing.expectEqual(@as(u32, 2), mock.delay_count);
}

test "stream_set skips the settle delay when the write faults" {
    setTestLogErrorHook(mockLogEmitError);
    var device = freshDevice();
    mock.fail_write_at = 0;
    try testing.expectEqual(nack, abi.fw_ov5640_stream_set(&device, 1));
    try testing.expectEqual(@as(u32, 0), mock.delay_count);
}

test "a hand-built device with no read callback answers null_ptr" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{
        .bus = .{ .write_reg = &mockWrite, .delay_ms = &mockDelay },
        .initialized = true,
    };
    var value: u8 = 0;
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_read_reg(&device, 0x300A, &value));
    try testing.expectEqual(@as(u32, 1), log_count);
}

test "a hand-built device with no write callback answers null_ptr" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{
        .bus = .{ .read_reg = &mockRead, .delay_ms = &mockDelay },
        .initialized = true,
    };
    log_count = 0;
    try testing.expectEqual(null_ptr, abi.fw_ov5640_write_reg(&device, 0x300A, 0x01));
    try testing.expectEqual(@as(u32, 1), log_count);
}

test "a hand-built device with no delay callback still streams" {
    setTestLogErrorHook(mockLogEmitError);
    mock.reset();
    var device: abi.Device = .{
        .bus = .{ .read_reg = &mockRead, .write_reg = &mockWrite },
        .address = 0x3C,
        .initialized = true,
    };
    try testing.expectEqual(@as(u16, 0), abi.fw_ov5640_stream_set(&device, 1));
    try testing.expectEqual(@as(u32, 0), mock.delay_count);
}

test "exported layouts match the caller-owned c structs" {
    setTestLogErrorHook(mockLogEmitError);
    const word = @sizeOf(usize);
    try testing.expectEqual(word * 4, @sizeOf(abi.Bus));
    try testing.expectEqual(word * 5, @sizeOf(abi.Device));
    try testing.expectEqual(word * 4, @offsetOf(abi.Device, "address"));
    try testing.expectEqual(@as(usize, 16), @sizeOf(abi.JpegStatus));
}

const abi = @This();
const testing = std.testing;

var log_count: u32 = 0;
var last_tag: [*:0]const u8 = "";
var last_message: [*:0]const u8 = "";

/// Link-time substitute for the real `fw_core` log sink.
fn mockLogEmitError(log_tag: [*:0]const u8, message: [*:0]const u8) void {
    log_count += 1;
    last_tag = log_tag;
    last_message = message;
}

fn lastMessageIs(expected: []const u8) bool {
    return std.mem.eql(u8, std.mem.span(last_message), expected);
}

fn lastTagIs(expected: []const u8) bool {
    return std.mem.eql(u8, std.mem.span(last_tag), expected);
}

const no_failure: u32 = std.math.maxInt(u32);
const nack: u16 = 0x407;
const null_ptr: u16 = 0x504;
const invalid_arg: u16 = 0x103;
const not_found: u16 = 0x106;
const not_supported: u16 = 0x107;
const not_initialized: u16 = 0x10F;

const WriteRecord = struct { address: u8 = 0, reg: u16 = 0, value: u8 = 0 };

/// Mock SCCB device: a flat register file plus the fixture's injection knobs.
const Mock = struct {
    regs: [0x10000]u8 = @splat(0),
    writes: [512]WriteRecord = @splat(.{}),
    delays: [64]u32 = @splat(0),
    read_count: u32 = 0,
    write_count: u32 = 0,
    delay_count: u32 = 0,
    fail_write_at: u32 = no_failure,
    forced_read_error: u16 = 0,
    primary_present: bool = true,
    secondary_present: bool = false,
    corrupt_read: bool = false,
    corrupt_reg: u16 = 0,
    corrupt_value: u8 = 0,

    fn reset(self: *Mock) void {
        self.* = .{};
        self.regs[0x300A] = 0x56;
        self.regs[0x300B] = 0x40;
    }

    fn present(self: *Mock, address: u8) bool {
        if (address == 0x3C) return self.primary_present;
        if (address == 0x3D) return self.secondary_present;
        return false;
    }
};

var mock: Mock = .{};

fn mockRead(ctx: ?*anyopaque, address: u8, reg: u16, out_value: ?*u8) u16 {
    _ = ctx;
    mock.read_count += 1;
    if (mock.forced_read_error != 0) return mock.forced_read_error;
    if (!mock.present(address)) return nack;
    out_value.?.* = if (mock.corrupt_read and reg == mock.corrupt_reg)
        mock.corrupt_value
    else
        mock.regs[reg];
    return 0;
}

fn mockWrite(ctx: ?*anyopaque, address: u8, reg: u16, value: u8) u16 {
    _ = ctx;
    if (mock.write_count == mock.fail_write_at) return nack;
    if (!mock.present(address)) return nack;
    if (mock.write_count < mock.writes.len) {
        mock.writes[mock.write_count] = .{ .address = address, .reg = reg, .value = value };
    }
    mock.write_count += 1;
    mock.regs[reg] = value;
    return 0;
}

fn mockDelay(ctx: ?*anyopaque, milliseconds: u32) void {
    _ = ctx;
    if (mock.delay_count < mock.delays.len) mock.delays[mock.delay_count] = milliseconds;
    mock.delay_count += 1;
}

fn freshBus() abi.Bus {
    return .{
        .read_reg = &mockRead,
        .write_reg = &mockWrite,
        .delay_ms = &mockDelay,
        .ctx = null,
    };
}

/// Reset the fixture and hand back an initialized device.
fn freshDevice() abi.Device {
    mock.reset();
    log_count = 0;
    var device: abi.Device = .{};
    const bus = freshBus();
    std.debug.assert(abi.fw_ov5640_init(&device, &bus) == 0);
    return device;
}
