//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for `fw_ov5640_bind_i2c`: the one adapter that used to be
//! written out in every consuming app, translating between the part's SCCB
//! transport interface (`fw_ov5640_bus_t`, 16-bit register pointers) and the
//! house I2C seam `ra8_i2c_bus_ops_t`.
//!
//! Kept out of `ov5640.zig` deliberately, exactly as the C kept it out
//! of `fw_ov5640.c`: that membrane is the pure register-level driver and names
//! no bus abstraction. This file is the one place that does, so the split stays
//! readable in the link map. Same shape as `fw_lsm6dso_bind.c`, the sibling
//! binder.

const std = @import("std");
const driver = @import("ov5640.zig");
const framing = @import("internal/i2c_bind.zig");

/// Subset of `ra8_err_t` this binder returns on its own behalf. Transport
/// codes pass through from the bound seam untouched.
const BindError = enum(u16) {
    ok = 0,
    null_ptr = 0x504,
};

const ok: u16 = @backingInt(BindError.ok);
const null_ptr: u16 = @backingInt(BindError.null_ptr);

/// Component tag on this file's log lines, matching the C's call sites.
const tag: [*:0]const u8 = "ov5640_bind";

const ra8_log_emit_error = @import("fw_core").log.emitError;

const i2c_ops = @import("fw_if").i2c_bus_ops;

const WriteFn = i2c_ops.WriteFn;
const ReadFn = i2c_ops.ReadFn;
const TransferFn = i2c_ops.TransferFn;
pub const BusOps = i2c_ops.BusOps;

/// `fw_ov5640_i2c_ctx_t`: caller-owned binding state, holding the seam by
/// value. It is what the sensor's `ctx` cookie points at once bound, so it
/// must out-live the device.
pub const I2cCtx = extern struct {
    bus: BusOps = .{},
};

comptime {
    const word = @sizeOf(usize);
    std.debug.assert(@sizeOf(BusOps) == word * 4);
    std.debug.assert(@offsetOf(BusOps, "write") == 0);
    std.debug.assert(@offsetOf(BusOps, "read") == word);
    std.debug.assert(@offsetOf(BusOps, "transfer") == word * 2);
    std.debug.assert(@offsetOf(BusOps, "ctx") == word * 3);
    std.debug.assert(@sizeOf(I2cCtx) == @sizeOf(BusOps));
    std.debug.assert(@offsetOf(I2cCtx, "bus") == 0);
}

/// Log a rejected `nullptr` argument with the tag and message the C emitted.
fn logNull(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return null_ptr;
}

/// Read one register through the bound house seam: one write-RESTART-read of
/// the two-byte register pointer, which is exactly the seam's `transfer`
/// shape, so this adds no framing of its own beyond packing the pointer.
fn readTrampoline(ctx: ?*anyopaque, address: u8, reg: u16, out_value: ?*u8) callconv(.c) u16 {
    const raw_ctx = ctx orelse return logNull("i2c_read: ctx");
    const out = out_value orelse return logNull("i2c_read: out_value");
    const binding: *const I2cCtx = @ptrCast(@alignCast(raw_ctx));
    const transfer = binding.bus.transfer orelse return null_ptr;

    var pointer = framing.packReg(reg);
    return transfer(
        binding.bus.ctx,
        address,
        &pointer,
        @intCast(pointer.len),
        @ptrCast(out),
        1,
    );
}

/// Write one register through the bound house seam. The seam writes a whole
/// frame in one call, so `[reg_hi][reg_lo][value]` is staged contiguously and
/// sent as a single write terminated with STOP.
fn writeTrampoline(ctx: ?*anyopaque, address: u8, reg: u16, value: u8) callconv(.c) u16 {
    const raw_ctx = ctx orelse return logNull("i2c_write: ctx");
    const binding: *const I2cCtx = @ptrCast(@alignCast(raw_ctx));
    const write = binding.bus.write orelse return null_ptr;

    var frame = framing.packWrite(reg, value);
    return write(binding.bus.ctx, address, &frame, @intCast(frame.len), true);
}

/// `fw_ov5640_bind_i2c`: bind the sensor to the house I2C seam, delay
/// callback included. The delay stays a separate callback because the seam is
/// transfer-only by design and the sensor's reset and mode-switch waits are
/// real.
pub export fn fw_ov5640_bind_i2c(
    out_dev: ?*driver.Device,
    out_ctx: ?*I2cCtx,
    ops: ?*const BusOps,
    delay_ms: ?driver.DelayFn,
) callconv(.c) u16 {
    const device = out_dev orelse return logNull("bind_i2c: out_dev");
    const binding = out_ctx orelse return logNull("bind_i2c: out_ctx");
    const seam = ops orelse return logNull("bind_i2c: ops");
    if (delay_ms == null) return logNull("bind_i2c: delay_ms");
    if (seam.write == null) return logNull("bind_i2c: ops->write");
    if (seam.transfer == null) return logNull("bind_i2c: ops->transfer");

    binding.* = .{ .bus = seam.* };

    const bus = driver.Bus{
        .read_reg = readTrampoline,
        .write_reg = writeTrampoline,
        .delay_ms = delay_ms,
        .ctx = binding,
    };
    const bound = driver.fw_ov5640_init(device, &bus);
    if (bound != ok) {
        binding.* = .{};
    }
    return bound;
}
