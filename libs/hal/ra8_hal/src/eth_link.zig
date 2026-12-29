//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_link_status (RA8FW-617). ra8_eth keeps s_eth_state
//! and g_eth_mac_speed_resynced; the five debug globals live here.

const common = @import("hal_common.zig");
const eth = @import("internal/eth.zig");
const el = @import("internal/eth_link.zig");

const tag = "ETH";

inline fn ra8_eth_state_ptr() *eth.State {
    return @ptrCast(@alignCast(&@import("eth_core.zig").ra8_eth_state));
}
inline fn ra8_eth_mac_speed_resynced_ptr() *bool {
    return @ptrCast(@alignCast(&@import("eth_core.zig").ra8_eth_mac_speed_resynced));
}

inline fn ra8_rmac_mdio_c22_read(_p0: u8, _p1: u8, _p2: u8, _p3: *u16) u16 {
    const target = @import("rmac.zig").ra8_rmac_mdio_c22_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_rmac_set_link(_p0: u8, _p1: u8, _p2: u8, _p3: u8) u16 {
    const target = @import("rmac.zig").ra8_rmac_set_link;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_etha_set_mode(_p0: u8, _p1: u8) u16 {
    const target = @import("etha_life.zig").ra8_etha_set_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
const ra8_delay_ms = common.delayMs;

var ra8_eth_phy_bmsr_after_wait: u16 = 0;
var ra8_eth_anlpar: u16 = 0;
var ra8_eth_gbsr: u16 = 0;
var ra8_eth_resync_speed_lsc: u32 = 0;
var ra8_eth_resync_duplex: u32 = 0;

fn put(comptime T: type, p: *T, v: T) void {
    @as(*volatile T, p).* = v;
}

const Phy = struct {
    pub fn mdioRead(_: Phy, port: u8, reg: u8, out: *u16) u16 {
        return ra8_rmac_mdio_c22_read(port, el.phy_addr, reg, out);
    }
    pub fn setLink(_: Phy, port: u8, pis: u8, speed: u8, duplex: u8) u16 {
        return ra8_rmac_set_link(port, pis, speed, duplex);
    }
    pub fn ethaSetMode(_: Phy, port: u8, mode: u8) u16 {
        return ra8_etha_set_mode(port, mode);
    }
    pub fn delayMs(_: Phy, ms: u32) void {
        ra8_delay_ms(ms);
    }
    pub fn traceBmsr(_: Phy, bmsr: u16) void {
        put(u16, &ra8_eth_phy_bmsr_after_wait, bmsr);
    }
    pub fn traceAdvert(_: Phy, anlpar: u16, gbsr: u16) void {
        put(u16, &ra8_eth_anlpar, anlpar);
        put(u16, &ra8_eth_gbsr, gbsr);
    }
    pub fn traceResync(_: Phy, speed: u8, duplex: u8) void {
        put(u32, &ra8_eth_resync_speed_lsc, speed);
        put(u32, &ra8_eth_resync_duplex, duplex);
    }
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_eth_link_status(out_status: ?*el.Link) u16 {
    const opened = ra8_eth_state_ptr().*.opened != 0;
    return el.linkStatus(Phy{}, out_status, opened, ra8_eth_state_ptr().*.cfg.channel, &ra8_eth_mac_speed_resynced_ptr().*);
}
