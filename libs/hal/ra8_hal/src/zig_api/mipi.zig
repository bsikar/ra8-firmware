//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` MIPI CSI/DSI/PHY ABI.

const csi_info = @import("../internal/mipi_csi_info.zig");
const dsi_lc = @import("../internal/mipi_dsi_lifecycle.zig");
const phy_mod = @import("../internal/mipi_phy.zig");

pub const CsiModuleInfo = csi_info.ModuleInfo;
pub const DsiConfig = dsi_lc.Config;
pub const PhyConfig = phy_mod.Config;

pub const csi = struct {
    const ra8_mipi_csi_set_data_type_filter = @import("../direct/mipi_csi_config.zig").ra8_mipi_csi_set_data_type_filter;
    const ra8_mipi_csi_get_status = @import("../direct/mipi_csi_info.zig").ra8_mipi_csi_get_status;
    const ra8_mipi_csi_clear_status = @import("../direct/mipi_csi_info.zig").ra8_mipi_csi_clear_status;
    const ra8_mipi_csi_set_rx_irq_enable = @import("../direct/mipi_csi_info.zig").ra8_mipi_csi_set_rx_irq_enable;
    const ra8_mipi_csi_get_module_irq_status = @import("../direct/mipi_csi_info.zig").ra8_mipi_csi_get_module_irq_status;
    const ra8_mipi_csi_get_module_info = @import("../direct/mipi_csi_info.zig").ra8_mipi_csi_get_module_info;
    const ra8_mipi_csi_set_virtual_channels = @import("../direct/mipi_csi_irq.zig").ra8_mipi_csi_set_virtual_channels;

    pub const setDataTypeFilter = ra8_mipi_csi_set_data_type_filter;

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_csi_get_status(out_mask);
    }

    pub const clearStatus = ra8_mipi_csi_clear_status;

    pub const setRxIrqEnable = ra8_mipi_csi_set_rx_irq_enable;

    pub fn getModuleIrqStatus(out_mask: *u32) u16 {
        return ra8_mipi_csi_get_module_irq_status(out_mask);
    }

    pub fn getModuleInfo(out: *CsiModuleInfo) u16 {
        return ra8_mipi_csi_get_module_info(out);
    }

    pub const setVirtualChannels = ra8_mipi_csi_set_virtual_channels;
};

pub const dsi = struct {
    const ra8_mipi_dsi_init = @import("../direct/mipi_dsi_lifecycle.zig").ra8_mipi_dsi_init;
    const ra8_mipi_dsi_deinit = @import("../direct/mipi_dsi_lifecycle.zig").ra8_mipi_dsi_deinit;
    const ra8_mipi_dsi_soft_reset = @import("../direct/mipi_dsi_lanes.zig").ra8_mipi_dsi_soft_reset;
    const ra8_mipi_dsi_hs_clock_start = @import("../direct/mipi_dsi_lanes.zig").ra8_mipi_dsi_hs_clock_start;
    const ra8_mipi_dsi_hs_clock_stop = @import("../direct/mipi_dsi_lanes.zig").ra8_mipi_dsi_hs_clock_stop;
    const ra8_mipi_dsi_send_short_packet = @import("../direct/mipi_dsi_cmd.zig").ra8_mipi_dsi_send_short_packet;
    const ra8_mipi_dsi_send_long_packet = @import("../direct/mipi_dsi_cmd.zig").ra8_mipi_dsi_send_long_packet;
    const ra8_mipi_dsi_read_packet = @import("../direct/mipi_dsi_cmd.zig").ra8_mipi_dsi_read_packet;
    const ra8_mipi_dsi_enter_ulps = @import("../direct/mipi_dsi_command.zig").ra8_mipi_dsi_enter_ulps;
    const ra8_mipi_dsi_exit_ulps = @import("../direct/mipi_dsi_command.zig").ra8_mipi_dsi_exit_ulps;
    const ra8_mipi_dsi_get_status = @import("../direct/mipi_dsi_status.zig").ra8_mipi_dsi_get_status;
    const ra8_mipi_dsi_clear_status = @import("../direct/mipi_dsi_status.zig").ra8_mipi_dsi_clear_status;
    const ra8_mipi_dsi_video_stop = @import("../direct/mipi_dsi_video.zig").ra8_mipi_dsi_video_stop;

    pub fn init(cfg: *const DsiConfig) u16 {
        return ra8_mipi_dsi_init(cfg);
    }

    pub const deinit = ra8_mipi_dsi_deinit;

    pub const softReset = ra8_mipi_dsi_soft_reset;

    pub const hsClockStart = ra8_mipi_dsi_hs_clock_start;

    pub const hsClockStop = ra8_mipi_dsi_hs_clock_stop;

    pub const sendShortPacket = ra8_mipi_dsi_send_short_packet;

    pub fn sendLongPacket(cmd_id: u8, vc: u8, data: []const u8, low_power: bool) u16 {
        return ra8_mipi_dsi_send_long_packet(cmd_id, vc, data.ptr, @intCast(data.len), low_power);
    }

    pub fn readPacket(cmd_id: u8, vc: u8, param0: u8, param1: u8, rx: []u8) u16 {
        return ra8_mipi_dsi_read_packet(cmd_id, vc, param0, param1, rx.ptr, @intCast(rx.len));
    }

    pub const enterUlps = ra8_mipi_dsi_enter_ulps;

    pub const exitUlps = ra8_mipi_dsi_exit_ulps;

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_dsi_get_status(out_mask);
    }

    pub const clearStatus = ra8_mipi_dsi_clear_status;

    pub const videoStop = ra8_mipi_dsi_video_stop;
};

pub const phy = struct {
    const ra8_mipi_phy_init = @import("../direct/mipi_phy.zig").ra8_mipi_phy_init;
    const ra8_mipi_phy_deinit = @import("../direct/mipi_phy.zig").ra8_mipi_phy_deinit;
    const ra8_mipi_phy_reset = @import("../direct/mipi_phy.zig").ra8_mipi_phy_reset;
    const ra8_mipi_phy_get_status = @import("../direct/mipi_phy.zig").ra8_mipi_phy_get_status;
    const ra8_mipi_phy_is_ldo_stable = @import("../direct/mipi_phy.zig").ra8_mipi_phy_is_ldo_stable;
    const ra8_mipi_phy_is_pll_locked = @import("../direct/mipi_phy.zig").ra8_mipi_phy_is_pll_locked;
    const ra8_mipi_phy_wait_ready = @import("../direct/mipi_phy.zig").ra8_mipi_phy_wait_ready;
    const ra8_mipi_phy_set_lane_count = @import("../direct/mipi_phy.zig").ra8_mipi_phy_set_lane_count;
    const ra8_mipi_phy_get_lane_count = @import("../direct/mipi_phy.zig").ra8_mipi_phy_get_lane_count;
    const ra8_mipi_phy_get_state = @import("../direct/mipi_phy_ops.zig").ra8_mipi_phy_get_state;

    pub fn init(cfg: *const PhyConfig) u16 {
        return ra8_mipi_phy_init(cfg);
    }

    pub const deinit = ra8_mipi_phy_deinit;

    pub const reset = ra8_mipi_phy_reset;

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_phy_get_status(out_mask);
    }

    pub const isLdoStable = ra8_mipi_phy_is_ldo_stable;

    pub const isPllLocked = ra8_mipi_phy_is_pll_locked;

    pub const waitReady = ra8_mipi_phy_wait_ready;

    pub const setLaneCount = ra8_mipi_phy_set_lane_count;

    pub const getLaneCount = ra8_mipi_phy_get_lane_count;

    pub const getState = ra8_mipi_phy_get_state;
};

test "mipi facade exposes csi, dsi, and phy namespaces" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(csi, "getStatus"));
    try std.testing.expect(@hasDecl(dsi, "sendLongPacket"));
    try std.testing.expect(@hasDecl(phy, "waitReady"));
}
