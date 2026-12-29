//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for Ethernet, RMAC, ETHA, Layer3 switch, and BLE.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const eth_api = @import("../zig_api/eth.zig");
const root = @import("../ra8_hal.zig");
const eth = root.eth;
const ble = root.ble;
const etha = root.etha;
pub inline fn ra8_eth_init() Err {
    const target = @import("../eth_core.zig").ra8_eth_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_eth_open(_p0: ?*const eth.Cfg) Err {
    const target = @import("../eth_core.zig").ra8_eth_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_eth_close() Err {
    const target = @import("../eth_core.zig").ra8_eth_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_eth_write(_p0: ?[*]const u8, _p1: u32) Err {
    const target = @import("../eth_core.zig").ra8_eth_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_eth_read(_p0: ?[*]u8, _p1: u32, _p2: ?*u32) Err {
    const target = @import("../eth_core.zig").ra8_eth_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_eth_deinit() Err {
    const target = @import("../eth_core.zig").ra8_eth_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_eth_attach_handler(_p0: ?eth.EventFn, _p1: ?*anyopaque) void {
    const target = @import("../eth_core.zig").ra8_eth_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1));
}
pub inline fn ra8_eth_link_status(_p0: ?*eth.Link) Err {
    const target = @import("../eth_link.zig").ra8_eth_link_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub const ra8_eth_coma_bringup = eth_api.coma.ra8_eth_coma_bringup;
pub inline fn ra8_eth_rgmii_select(_p0: u8) Err {
    const target = @import("../eth.zig").ra8_eth_rgmii_select;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_etha_init(port: u8, cfg: *const eth.EthaConfig) Err {
    return etha.ra8_etha_init(port, @ptrCast(cfg));
}
pub const ra8_etha_set_mode = etha.ra8_etha_set_mode;
pub inline fn ra8_rmac_init(_p0: u8, _p1: ?*const eth.RmacConfig) Err {
    const target = @import("../rmac.zig").ra8_rmac_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_mdio_c22_read(_p0: u8, _p1: u8, _p2: u8, _p3: ?*u16) Err {
    const target = @import("../rmac.zig").ra8_rmac_mdio_c22_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rmac_mdio_c22_write(_p0: u8, _p1: u8, _p2: u8, _p3: u16) Err {
    const target = @import("../rmac.zig").ra8_rmac_mdio_c22_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_ble_attach_acl_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../ble.zig").ra8_ble_attach_acl_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ble_attach_event_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../ble.zig").ra8_ble_attach_event_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ble_bind_transport(_p0: ?*const anyopaque) Err {
    const target = @import("../ble.zig").ra8_ble_bind_transport;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ble_close() Err {
    const target = @import("../ble.zig").ra8_ble_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ble_dispatch() Err {
    const target = @import("../ble.zig").ra8_ble_dispatch;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ble_hci_send_acl_data(_p0: u16, _p1: ?*const anyopaque, _p2: u16) Err {
    const target = @import("../ble.zig").ra8_ble_hci_send_acl_data;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_ble_hci_send_command(_p0: u16, _p1: ?*const anyopaque, _p2: u8) Err {
    const target = @import("../ble.zig").ra8_ble_hci_send_command;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_ble_open(_p0: ?*const anyopaque) Err {
    const target = @import("../ble.zig").ra8_ble_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ble_rx_push(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../ble.zig").ra8_ble_rx_push;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ble_scan_start(_p0: u8, _p1: u16, _p2: u16) Err {
    const target = @import("../ble.zig").ra8_ble_scan_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_ble_set_advertising_data(_p0: ?*const anyopaque, _p1: u8) Err {
    const target = @import("../ble.zig").ra8_ble_set_advertising_data;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ble_set_advertising_enable(_p0: u8) Err {
    const target = @import("../ble.zig").ra8_ble_set_advertising_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ble_set_random_address(_p0: ?*const anyopaque) Err {
    const target = @import("../ble.zig").ra8_ble_set_random_address;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ble_unbind_transport() Err {
    const target = @import("../ble.zig").ra8_ble_unbind_transport;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_eth_clear_status(_p0: u32) Err {
    const target = @import("../eth_core.zig").ra8_eth_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_eth_dispatch() void {
    const target = @import("../eth_core.zig").ra8_eth_dispatch;
    target();
}
pub inline fn ra8_eth_enter_stop() Err {
    const target = @import("../eth_core.zig").ra8_eth_enter_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_eth_get_stats(_p0: ?*anyopaque) Err {
    const target = @import("../eth_core.zig").ra8_eth_get_stats;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_eth_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../eth_core.zig").ra8_eth_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_eth_test_inject_rx(_p0: ?*const anyopaque, _p1: u32) Err {
    const target = @import("../eth_core.zig").testInjectRx;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_layer3_switch_close() Err {
    const target = @import("../layer3_switch.zig").ra8_layer3_switch_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_layer3_switch_open(_p0: ?*const anyopaque) Err {
    const target = @import("../layer3_switch.zig").ra8_layer3_switch_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_layer3_switch_route_add(_p0: ?*const anyopaque) Err {
    const target = @import("../layer3_switch.zig").ra8_layer3_switch_route_add;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_layer3_switch_route_delete(_p0: u32, _p1: u32) Err {
    const target = @import("../layer3_switch.zig").ra8_layer3_switch_route_delete;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_layer3_switch_status_get(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../layer3_switch.zig").ra8_layer3_switch_status_get;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_attach_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) Err {
    const target = @import("../rmac.zig").ra8_rmac_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rmac_clear_status(_p0: u8, _p1: u32, _p2: u32, _p3: u32, _p4: u32) Err {
    const target = @import("../rmac_mgmt.zig").ra8_rmac_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rmac_deinit(_p0: u8) Err {
    const target = @import("../rmac.zig").ra8_rmac_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rmac_dispatch(_p0: u8) void {
    const target = @import("../rmac.zig").ra8_rmac_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_rmac_enter_stop(_p0: u8) Err {
    const target = @import("../rmac.zig").ra8_rmac_enter_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rmac_exit_stop(_p0: u8) Err {
    const target = @import("../rmac.zig").ra8_rmac_exit_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rmac_get_status(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../rmac_mgmt.zig").ra8_rmac_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_mdio_c45_read(_p0: u8, _p1: u8, _p2: u8, _p3: u16, _p4: ?*anyopaque) Err {
    const target = @import("../rmac.zig").ra8_rmac_mdio_c45_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rmac_mdio_c45_write(_p0: u8, _p1: u8, _p2: u8, _p3: u16, _p4: u16) Err {
    const target = @import("../rmac.zig").ra8_rmac_mdio_c45_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rmac_phy_auto_neg_start(_p0: u8, _p1: u8) Err {
    const target = @import("../rmac_phy.zig").ra8_rmac_phy_auto_neg_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_phy_auto_neg_wait(_p0: u8, _p1: u8, _p2: u32, _p3: ?*anyopaque) Err {
    const target = @import("../rmac_phy.zig").ra8_rmac_phy_auto_neg_wait;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rmac_phy_auto_negotiate_start() Err {
    const target = @import("../rmac_phy_drv.zig").ra8_rmac_phy_auto_negotiate_start;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rmac_phy_close() Err {
    const target = @import("../rmac_phy_drv.zig").ra8_rmac_phy_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rmac_phy_link_status(_p0: u8, _p1: u8, _p2: ?*anyopaque) Err {
    const target = @import("../rmac_phy.zig").ra8_rmac_phy_link_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rmac_phy_link_status_get(_p0: ?*anyopaque) Err {
    const target = @import("../rmac_phy_drv.zig").ra8_rmac_phy_link_status_get;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rmac_phy_lsi_get(_p0: ?*anyopaque) Err {
    const target = @import("../rmac_phy_drv.zig").ra8_rmac_phy_lsi_get;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rmac_phy_mdio_read(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../rmac_phy_drv.zig").ra8_rmac_phy_mdio_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_phy_mdio_write(_p0: u8, _p1: u16) Err {
    const target = @import("../rmac_phy_drv.zig").ra8_rmac_phy_mdio_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_phy_open(_p0: ?*const anyopaque) Err {
    const target = @import("../rmac_phy_drv.zig").ra8_rmac_phy_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rmac_phy_reset(_p0: u8, _p1: u8) Err {
    const target = @import("../rmac_phy.zig").ra8_rmac_phy_reset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_phy_set_advertise(_p0: u8, _p1: u8, _p2: u16) Err {
    const target = @import("../rmac_phy.zig").ra8_rmac_phy_set_advertise;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rmac_read_stats(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../rmac_mgmt.zig").ra8_rmac_read_stats;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_set_frame_size(_p0: u8, _p1: bool, _p2: u16, _p3: u16) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_frame_size;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rmac_set_link(_p0: u8, _p1: u8, _p2: u8, _p3: u8) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_link;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rmac_set_loopback(_p0: u8, _p1: bool) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_loopback;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_set_lpi(_p0: u8, _p1: bool) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_lpi;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_set_mac_address(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_mac_address;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_set_magic_packet(_p0: u8, _p1: bool) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_magic_packet;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_set_pause_frame(_p0: u8, _p1: u8, _p2: u16, _p3: u8, _p4: u8) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_pause_frame;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rmac_set_pfc_group(_p0: u8, _p1: u8, _p2: u8) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_pfc_group;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rmac_set_ptp_filter(_p0: u8, _p1: u8, _p2: u8, _p3: u8, _p4: bool, _p5: bool) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_ptp_filter;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_rmac_set_rx_filter(_p0: u8, _p1: u32) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_rx_filter;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rmac_set_vlan_framing(_p0: u8, _p1: bool, _p2: bool) Err {
    const target = @import("../rmac.zig").ra8_rmac_set_vlan_framing;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
