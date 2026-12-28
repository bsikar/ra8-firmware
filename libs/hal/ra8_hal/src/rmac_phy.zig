//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the RMAC Clause 22 PHY helpers (RA8FW-744). The MDIO
//! primitives stay in ra8_rmac; the register snapshots stay in
//! ra8_rmac_mgmt.

const common = @import("hal_common.zig");
const phy = @import("internal/rmac_phy.zig");

const tag = "RMAC";

inline fn ra8_rmac_mdio_c22_read(_p0: u8, _p1: u8, _p2: u8, _p3: *u16) u16 {
    const target = @import("rmac.zig").ra8_rmac_mdio_c22_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_rmac_mdio_c22_write(_p0: u8, _p1: u8, _p2: u8, _p3: u16) u16 {
    const target = @import("rmac.zig").ra8_rmac_mdio_c22_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}

comptime {
    if (@sizeOf(phy.Link) != 2 or @offsetOf(phy.Link, "speed") != 1) @compileError("Link must match ra8_rmac_phy_link_t");
}

const C = struct {
    pub fn read(_: C, port: u8, addr: u8, reg: u8, out: *u16) u16 {
        return ra8_rmac_mdio_c22_read(port, addr, reg, out);
    }
    pub fn write(_: C, port: u8, addr: u8, reg: u8, value: u16) u16 {
        return ra8_rmac_mdio_c22_write(port, addr, reg, value);
    }
    pub const logError = common.Log(tag).logError;
};

pub fn ra8_rmac_phy_reset(port: u8, phy_addr: u8) u16 {
    return phy.reset(C{}, port, phy_addr);
}

pub fn ra8_rmac_phy_set_advertise(port: u8, phy_addr: u8, capabilities: u16) u16 {
    return phy.setAdvertise(C{}, port, phy_addr, capabilities);
}

pub fn ra8_rmac_phy_auto_neg_start(port: u8, phy_addr: u8) u16 {
    return phy.autoNegStart(C{}, port, phy_addr);
}

pub fn ra8_rmac_phy_auto_neg_wait(port: u8, phy_addr: u8, timeout_ms: u32, out: ?*phy.Link) u16 {
    return phy.autoNegWait(C{}, port, phy_addr, timeout_ms, out);
}

pub fn ra8_rmac_phy_link_status(port: u8, phy_addr: u8, out: ?*phy.Link) u16 {
    return phy.linkStatus(C{}, port, phy_addr, out);
}
