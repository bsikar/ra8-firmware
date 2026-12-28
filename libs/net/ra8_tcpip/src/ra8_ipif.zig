//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig facade for `ra8_ipif` (delegates directly to `net_types.ipif`).

const fw_wifi = @import("fw_wifi");
const nt = @import("net_types");

pub fn ra8_ipif_up(ipif_opt: ?*nt.Ra8Ipif, cfg_opt: ?*const nt.Ra8IpifCfg) callconv(.c) u16 {
    return nt.ra8_ipif_up(ipif_opt, cfg_opt);
}

pub fn ra8_ipif_dhcp(ipif_opt: ?*nt.Ra8Ipif, out_opt: ?*fw_wifi.Lease) callconv(.c) u16 {
    return nt.ra8_ipif_dhcp(ipif_opt, out_opt);
}

pub fn ra8_ipif_down(ipif_opt: ?*nt.Ra8Ipif) callconv(.c) u16 {
    return nt.ra8_ipif_down(ipif_opt);
}
