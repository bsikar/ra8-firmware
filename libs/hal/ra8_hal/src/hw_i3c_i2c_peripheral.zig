//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-exporting Zig helpers for the I3C legacy-I2C responder.

const common = @import("hal_common.zig");
const p = @import("internal/i3c_i2c_peripheral.zig");
const val_ok = common.ok;
const val_err_invalid_arg = common.err_invalid_arg;
const val_err_null_ptr = common.err_null_ptr;
const val_err_hw_timeout = common.err_hw_timeout;

pub const Cfg = p.Cfg;
const mstp_i3c: u16 = (1 << 8) | 4;
const tag = "IICBP";

fn logError(msg: [:0]const u8) void {
    common.logError(tag, msg);
}

fn timedOut(msg: [:0]const u8) u16 {
    logError(msg);
    common.logErrorVal(tag, "Error", val_err_hw_timeout);
    return val_err_hw_timeout;
}

pub fn open(channel: u8, cfg: ?*const p.Cfg) u16 {
    const c = cfg orelse {
        logError("ra8_i3c_i2c_peripheral_open: cfg null");
        return val_err_null_ptr;
    };
    const block = p.regsFor(channel) orelse {
        logError("ra8_i3c_i2c_peripheral_open: channel out of range");
        return val_err_invalid_arg;
    };
    if (c.peripheral_addr_7b > p.max_addr_7b) return val_err_invalid_arg;
    const mst_err = common.ra8_mstp_enable(mstp_i3c);
    if (mst_err == val_ok) {
        p.configure(block, c.*);
        common.logInfoVal(tag, "ra8_i3c_i2c_peripheral_open ch", channel);
    }
    return mst_err;
}

pub fn close(channel: u8) u16 {
    const block = p.regsFor(channel) orelse return val_err_invalid_arg;
    p.clear(block);
    return common.ra8_mstp_disable(mstp_i3c);
}

pub fn send(channel: u8, data: ?[*]const u8, len: u32) u16 {
    const block = p.regsFor(channel) orelse return val_err_invalid_arg;
    if (len == 0) return val_ok;
    const bytes = data orelse {
        logError("ra8_i3c_i2c_peripheral_send: data null");
        return val_err_null_ptr;
    };
    p.send(block, bytes[0..len], p.spin_budget) catch
        return timedOut("ra8_i3c_i2c_peripheral_send: TDBEF0 wait");
    return val_ok;
}

pub fn receive(channel: u8, buf: ?[*]u8, len: u32) u16 {
    const block = p.regsFor(channel) orelse return val_err_invalid_arg;
    if (len == 0) return val_ok;
    const bytes = buf orelse {
        logError("ra8_i3c_i2c_peripheral_receive: buf null");
        return val_err_null_ptr;
    };
    p.receive(block, bytes[0..len], p.spin_budget) catch
        return timedOut("ra8_i3c_i2c_peripheral_receive: RDBFF0 wait");
    return val_ok;
}

pub fn status(channel: u8, out_mask: ?*u8) u16 {
    const out = out_mask orelse {
        logError("ra8_i3c_i2c_peripheral_status: out_mask null");
        return val_err_null_ptr;
    };
    const block = p.regsFor(channel) orelse return val_err_invalid_arg;
    out.* = p.statusMask(block);
    return val_ok;
}
