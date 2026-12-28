//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-exporting Zig helpers for the I3C legacy-I2C responder.

const common = @import("hal_common.zig");
const p = @import("internal/i3c_i2c_peripheral.zig");
const k_ra8_ok = common.k_ra8_ok;
const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;

pub const Cfg = p.Cfg;
const mstp_i3c: u16 = (1 << 8) | 4;
const tag = "IICBP";

fn logError(msg: [:0]const u8) void {
    common.logError(tag, msg);
}

fn timedOut(msg: [:0]const u8) u16 {
    logError(msg);
    common.logErrorVal(tag, "Error", k_ra8_err_hw_timeout);
    return k_ra8_err_hw_timeout;
}

pub fn open(channel: u8, cfg: ?*const p.Cfg) u16 {
    const c = cfg orelse {
        logError("ra8_i3c_i2c_peripheral_open: cfg null");
        return k_ra8_err_null_ptr;
    };
    const block = p.regsFor(channel) orelse {
        logError("ra8_i3c_i2c_peripheral_open: channel out of range");
        return k_ra8_err_invalid_arg;
    };
    if (c.peripheral_addr_7b > p.max_addr_7b) return k_ra8_err_invalid_arg;
    const mst_err = common.ra8_mstp_enable(mstp_i3c);
    if (mst_err == k_ra8_ok) {
        p.configure(block, c.*);
        common.logInfoVal(tag, "ra8_i3c_i2c_peripheral_open ch", channel);
    }
    return mst_err;
}

pub fn close(channel: u8) u16 {
    const block = p.regsFor(channel) orelse return k_ra8_err_invalid_arg;
    p.clear(block);
    return common.ra8_mstp_disable(mstp_i3c);
}

pub fn send(channel: u8, data: ?[*]const u8, len: u32) u16 {
    const block = p.regsFor(channel) orelse return k_ra8_err_invalid_arg;
    if (len == 0) return k_ra8_ok;
    const bytes = data orelse {
        logError("ra8_i3c_i2c_peripheral_send: data null");
        return k_ra8_err_null_ptr;
    };
    p.send(block, bytes[0..len], p.spin_budget) catch
        return timedOut("ra8_i3c_i2c_peripheral_send: TDBEF0 wait");
    return k_ra8_ok;
}

pub fn receive(channel: u8, buf: ?[*]u8, len: u32) u16 {
    const block = p.regsFor(channel) orelse return k_ra8_err_invalid_arg;
    if (len == 0) return k_ra8_ok;
    const bytes = buf orelse {
        logError("ra8_i3c_i2c_peripheral_receive: buf null");
        return k_ra8_err_null_ptr;
    };
    p.receive(block, bytes[0..len], p.spin_budget) catch
        return timedOut("ra8_i3c_i2c_peripheral_receive: RDBFF0 wait");
    return k_ra8_ok;
}

pub fn status(channel: u8, out_mask: ?*u8) u16 {
    const out = out_mask orelse {
        logError("ra8_i3c_i2c_peripheral_status: out_mask null");
        return k_ra8_err_null_ptr;
    };
    const block = p.regsFor(channel) orelse return k_ra8_err_invalid_arg;
    out.* = p.statusMask(block);
    return k_ra8_ok;
}
