//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the I3C I2C-mode delegators (RA8FW-824): each guards
//! the channel and forwards to ra8_i3c_i2c_*.

const common = @import("../hal_common.zig");
const hw_periph = @import("../hw_i3c_i2c_peripheral.zig");
const compat = @import("../internal/i3c_i2c_mode.zig");

const tag = "I3C";
const Chan = compat.Chan;
/// `ra8_i3c_peripheral_cfg_t` and `ra8_i3c_i2c_peripheral_cfg_t` share this shape.
pub const PeripheralCfg = extern struct { peripheral_addr_7b: u8, general_call: u8 };

comptime {
    if (@sizeOf(PeripheralCfg) != 2) @compileError("peripheral cfg is 2 bytes");
}

inline fn ra8_i3c_chan_ptr() *[1]Chan {
    return @ptrCast(@alignCast(@import("../i3c_life.zig").ra8_i3c_chan_slot.ptr()));
}
inline fn ra8_i3c_i2c_set_clock(_p0: u8, _p1: u32, _p2: u32) u16 {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_set_clock;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2)));
}
const ra8_i3c_i2c_scan = @import("i3c_i2c_control.zig").ra8_i3c_i2c_scan;
const ra8_i3c_i2c_get_errors = @import("i3c_i2c_control.zig").ra8_i3c_i2c_get_errors;
const ra8_i3c_i2c_clear_errors = @import("i3c_i2c_control.zig").ra8_i3c_i2c_clear_errors;
const ra8_i3c_i2c_abort = @import("i3c_i2c_control.zig").ra8_i3c_i2c_abort;

fn guard(channel: u8) ?u16 {
    return compat.guard(&ra8_i3c_chan_ptr().*, channel);
}

pub fn ra8_i3c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) u16 {
    if (guard(channel)) |rc| return rc;
    return ra8_i3c_i2c_set_clock(channel, bus_hz, pclka_hz);
}

pub fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: ?*bool) u16 {
    if (guard(channel)) |rc| return rc;
    return ra8_i3c_i2c_scan(channel, addr, out_acked);
}

pub fn ra8_i3c_get_errors(channel: u8, out_mask: ?*u8) u16 {
    if (guard(channel)) |rc| return rc;
    return ra8_i3c_i2c_get_errors(channel, out_mask);
}

pub fn ra8_i3c_clear_errors(channel: u8) u16 {
    if (guard(channel)) |rc| return rc;
    return ra8_i3c_i2c_clear_errors(channel);
}

pub fn ra8_i3c_abort(channel: u8) u16 {
    if (guard(channel)) |rc| return rc;
    return ra8_i3c_i2c_abort(channel);
}

/// Responder open is a self-contained bring-up: on success the channel is
/// marked I2C and initialized so the other peripheral calls pass the guard.
pub fn ra8_i3c_peripheral_open(channel: u8, cfg: ?*const PeripheralCfg) u16 {
    const c = cfg orelse {
        common.logError(tag, "peripheral_open: cfg");
        return common.err_null_ptr;
    };
    if (channel >= ra8_i3c_chan_ptr().*.len) return common.err_invalid_arg;
    const bcfg = PeripheralCfg{ .peripheral_addr_7b = c.peripheral_addr_7b, .general_call = c.general_call };
    const rc = hw_periph.open(channel, @ptrCast(&bcfg));
    if (rc == common.ok) ra8_i3c_chan_ptr().*[channel] = .{ .initialized = true, .mode = compat.mode_i2c };
    return rc;
}

pub fn ra8_i3c_peripheral_close(channel: u8) u16 {
    if (guard(channel)) |rc| return rc;
    return hw_periph.close(channel);
}

pub fn ra8_i3c_peripheral_send(channel: u8, data: ?[*]const u8, len: u32) u16 {
    if (guard(channel)) |rc| return rc;
    return hw_periph.send(channel, data, len);
}

pub fn ra8_i3c_peripheral_receive(channel: u8, buf: ?[*]u8, len: u32) u16 {
    if (guard(channel)) |rc| return rc;
    return hw_periph.receive(channel, buf, len);
}

pub fn ra8_i3c_peripheral_status(channel: u8, out_mask: ?*u8) u16 {
    if (guard(channel)) |rc| return rc;
    return hw_periph.status(channel, out_mask);
}
