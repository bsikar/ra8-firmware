//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-exporting Zig helpers for RMAC PHY Clause 22 operations.

const common = @import("hal_common.zig");
const phy = @import("internal/rmac_phy.zig");

const tag = "RMAC_PHY";

extern fn ra8_rmac_mdio_c22_read(port: u8, phy_addr: u8, reg_addr: u8, out_val: *u16) u16;
extern fn ra8_rmac_mdio_c22_write(port: u8, phy_addr: u8, reg_addr: u8, val: u16) u16;

const C = struct {
    pub fn read(_: C, port: u8, addr: u8, reg: u8, out: *u16) u16 {
        return ra8_rmac_mdio_c22_read(port, addr, reg, out);
    }
    pub fn write(_: C, port: u8, addr: u8, reg: u8, value: u16) u16 {
        return ra8_rmac_mdio_c22_write(port, addr, reg, value);
    }
    pub fn logError(_: C, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
};

pub fn reset(port: u8, phy_addr: u8) u16 {
    return phy.reset(C{}, port, phy_addr);
}

pub fn setAdvertise(port: u8, phy_addr: u8, capabilities: u16) u16 {
    return phy.setAdvertise(C{}, port, phy_addr, capabilities);
}

pub fn autoNegStart(port: u8, phy_addr: u8) u16 {
    return phy.autoNegStart(C{}, port, phy_addr);
}

pub fn autoNegWait(port: u8, phy_addr: u8, timeout_ms: u32, out: ?*phy.Link) u16 {
    return phy.autoNegWait(C{}, port, phy_addr, timeout_ms, out);
}

pub fn linkStatus(port: u8, phy_addr: u8, out: ?*phy.Link) u16 {
    return phy.linkStatus(C{}, port, phy_addr, out);
}
