//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for I3C write, read and transfer (RA8FW-823). Native mode runs
//! internal/i3c_xfer.zig; I2C mode goes to ra8_i3c_i2c_*.

const common = @import("hal_common.zig");
const xfer = @import("internal/i3c_xfer.zig");
const ccc = @import("internal/i3c_ccc.zig");
const ctl = @import("internal/i3c_ctl.zig");

const tag = "I3C";
const mode_i2c: u8 = 1;
const Chan = extern struct { initialized: bool, mode: u8 };

inline fn ra8_i3c_chan_ptr() *[1]Chan {
    return @ptrCast(@alignCast(@import("i3c_life.zig").ra8_i3c_chan_slot.ptr()));
}
inline fn ra8_i3c_i2c_write(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u32, _p4: bool) u16 {
    const target = @import("i3c_i2c.zig").ra8_i3c_i2c_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_i3c_i2c_read(_p0: u8, _p1: u8, _p2: ?[*]u8, _p3: u32, _p4: bool) u16 {
    const target = @import("i3c_i2c.zig").ra8_i3c_i2c_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_i3c_i2c_transfer(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u32, _p4: ?[*]u8, _p5: u32) u16 {
    const target = @import("i3c_i2c.zig").ra8_i3c_i2c_transfer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4), common.coerceArg(P[5].?, _p5)));
}

const Mmio = common.FixedMmio(ctl.base);

/// Channel range then initialized; null when the native path may run.
fn gate(channel: u8) ?u16 {
    if (channel >= ra8_i3c_chan_ptr().*.len) return common.err_invalid_arg;
    if (!ra8_i3c_chan_ptr().*[channel].initialized) return common.err_invalid_state;
    return null;
}

pub fn ra8_i3c_write(channel: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) u16 {
    if (gate(channel)) |rc| return rc;
    if (ra8_i3c_chan_ptr().*[channel].mode == mode_i2c) return ra8_i3c_i2c_write(channel, addr, data, len, restart);
    if (addr > ccc.addr_mask) return common.err_invalid_arg;
    if (len > 0 and data == null) return common.err_null_ptr;
    if (len > xfer.length_max) return common.err_invalid_arg;
    const bytes: []const u8 = if (data) |d| d[0..len] else &.{};
    xfer.write(Mmio{}, addr, bytes);
    return common.ok;
}

pub fn ra8_i3c_read(channel: u8, addr: u8, buf: ?[*]u8, len: u32, restart: bool) u16 {
    if (gate(channel)) |rc| return rc;
    if (ra8_i3c_chan_ptr().*[channel].mode == mode_i2c) return ra8_i3c_i2c_read(channel, addr, buf, len, restart);
    const b = buf orelse {
        common.logError(tag, "buf must not be nullptr");
        return common.err_null_ptr;
    };
    if (addr > ccc.addr_mask) return common.err_invalid_arg;
    if (len == 0 or len > xfer.length_max) return common.err_invalid_arg;
    xfer.read(Mmio{}, addr, b[0..len]);
    return common.ok;
}

pub fn ra8_i3c_transfer(channel: u8, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
    if (channel >= ra8_i3c_chan_ptr().*.len) return common.err_invalid_arg;
    if (ra8_i3c_chan_ptr().*[channel].mode != mode_i2c) return common.err_invalid_state;
    return ra8_i3c_i2c_transfer(channel, addr, wr, wr_len, rd, rd_len);
}
