//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Renesas Ethernet MAC (RMAC) and on-chip MDIO PHY helper.

const impl = @import("../internal/rmac.zig");
const mgmt_impl = @import("../internal/rmac_mgmt.zig");
const phy_impl = @import("../internal/rmac_phy.zig");

const unit = @import("../rmac.zig");
const mgmt_unit = @import("../rmac_mgmt.zig");
const phy_unit = @import("../rmac_phy.zig");

pub const Config = impl.Config;
pub const Status = mgmt_impl.Status;
pub const Stats = mgmt_impl.Stats;
pub const EventFn = *const fn (ctx: ?*anyopaque, port: u8, err_mask: u32, m0: u32, m1: u32, m2: u32) void;

pub const init = unit.ra8_rmac_init;
pub const deinit = unit.ra8_rmac_deinit;
pub const enterStop = unit.ra8_rmac_enter_stop;
pub const exitStop = unit.ra8_rmac_exit_stop;
pub const setMacAddress = unit.ra8_rmac_set_mac_address;
pub const setRxFilter = unit.ra8_rmac_set_rx_filter;
pub const setPtpFilter = unit.ra8_rmac_set_ptp_filter;
pub const setFrameSize = unit.ra8_rmac_set_frame_size;
pub const setVlanFraming = unit.ra8_rmac_set_vlan_framing;
pub const setPauseFrame = unit.ra8_rmac_set_pause_frame;
pub const setPfcGroup = unit.ra8_rmac_set_pfc_group;
pub const setLpi = unit.ra8_rmac_set_lpi;
pub const setMagicPacket = unit.ra8_rmac_set_magic_packet;
pub const setLoopback = unit.ra8_rmac_set_loopback;
pub const setLink = unit.ra8_rmac_set_link;
pub const mdioC22Read = unit.ra8_rmac_mdio_c22_read;
pub const mdioC22Write = unit.ra8_rmac_mdio_c22_write;
pub const mdioC45Read = unit.ra8_rmac_mdio_c45_read;
pub const mdioC45Write = unit.ra8_rmac_mdio_c45_write;
pub const attachHandler = unit.ra8_rmac_attach_handler;
pub const dispatch = unit.ra8_rmac_dispatch;

pub const getStatus = mgmt_unit.ra8_rmac_get_status;
pub const clearStatus = mgmt_unit.ra8_rmac_clear_status;
pub const readStats = mgmt_unit.ra8_rmac_read_stats;

pub const phy = struct {
    pub const Link = phy_impl.Link;

    pub const reset = phy_unit.ra8_rmac_phy_reset;
    pub const setAdvertise = phy_unit.ra8_rmac_phy_set_advertise;
    pub const autoNegStart = phy_unit.ra8_rmac_phy_auto_neg_start;
    pub const autoNegWait = phy_unit.ra8_rmac_phy_auto_neg_wait;
    pub const linkStatus = phy_unit.ra8_rmac_phy_link_status;
};

pub const PhyLink = @import("../internal/rmac_phy.zig").Link;
pub const PhyDrvLink = @import("../internal/rmac_phy_drv.zig").Link;
pub const PhyCfg = @import("../rmac_phy_drv.zig").Cfg;
pub const PhyIoCfg = @import("../rmac_phy_drv.zig").IoCfg;
