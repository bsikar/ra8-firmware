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
    extern fn ra8_mipi_csi_set_data_type_filter(low_mask: u32, high_mask: u32) callconv(.c) u16;
    extern fn ra8_mipi_csi_get_status(out_mask: ?*u32) callconv(.c) u16;
    extern fn ra8_mipi_csi_clear_status(mask: u32) callconv(.c) u16;
    extern fn ra8_mipi_csi_set_rx_irq_enable(mask: u32) callconv(.c) u16;
    extern fn ra8_mipi_csi_get_module_irq_status(out_mask: ?*u32) callconv(.c) u16;
    extern fn ra8_mipi_csi_get_module_info(out: ?*CsiModuleInfo) callconv(.c) u16;
    extern fn ra8_mipi_csi_set_virtual_channels(vc_mask: u16) callconv(.c) u16;

    pub fn setDataTypeFilter(low_mask: u32, high_mask: u32) u16 {
        return ra8_mipi_csi_set_data_type_filter(low_mask, high_mask);
    }

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_csi_get_status(out_mask);
    }

    pub fn clearStatus(mask: u32) u16 {
        return ra8_mipi_csi_clear_status(mask);
    }

    pub fn setRxIrqEnable(mask: u32) u16 {
        return ra8_mipi_csi_set_rx_irq_enable(mask);
    }

    pub fn getModuleIrqStatus(out_mask: *u32) u16 {
        return ra8_mipi_csi_get_module_irq_status(out_mask);
    }

    pub fn getModuleInfo(out: *CsiModuleInfo) u16 {
        return ra8_mipi_csi_get_module_info(out);
    }

    pub fn setVirtualChannels(vc_mask: u16) u16 {
        return ra8_mipi_csi_set_virtual_channels(vc_mask);
    }
};

pub const dsi = struct {
    extern fn ra8_mipi_dsi_init(cfg: ?*const DsiConfig) callconv(.c) u16;
    extern fn ra8_mipi_dsi_deinit() callconv(.c) u16;
    extern fn ra8_mipi_dsi_soft_reset() callconv(.c) u16;
    extern fn ra8_mipi_dsi_hs_clock_start() callconv(.c) u16;
    extern fn ra8_mipi_dsi_hs_clock_stop() callconv(.c) u16;
    extern fn ra8_mipi_dsi_send_short_packet(cmd_id: u8, vc: u8, param0: u8, param1: u8) callconv(.c) u16;
    extern fn ra8_mipi_dsi_send_long_packet(cmd_id: u8, vc: u8, data: ?[*]const u8, tx_len: u16, low_power: bool) callconv(.c) u16;
    extern fn ra8_mipi_dsi_read_packet(cmd_id: u8, vc: u8, param0: u8, param1: u8, rx: ?[*]u8, rx_len: u16) callconv(.c) u16;
    extern fn ra8_mipi_dsi_enter_ulps() callconv(.c) u16;
    extern fn ra8_mipi_dsi_exit_ulps() callconv(.c) u16;
    extern fn ra8_mipi_dsi_get_status(out_mask: ?*u32) callconv(.c) u16;
    extern fn ra8_mipi_dsi_clear_status(mask: u32) callconv(.c) u16;
    extern fn ra8_mipi_dsi_video_stop() callconv(.c) u16;

    pub fn init(cfg: *const DsiConfig) u16 {
        return ra8_mipi_dsi_init(cfg);
    }

    pub fn deinit() u16 {
        return ra8_mipi_dsi_deinit();
    }

    pub fn softReset() u16 {
        return ra8_mipi_dsi_soft_reset();
    }

    pub fn hsClockStart() u16 {
        return ra8_mipi_dsi_hs_clock_start();
    }

    pub fn hsClockStop() u16 {
        return ra8_mipi_dsi_hs_clock_stop();
    }

    pub fn sendShortPacket(cmd_id: u8, vc: u8, param0: u8, param1: u8) u16 {
        return ra8_mipi_dsi_send_short_packet(cmd_id, vc, param0, param1);
    }

    pub fn sendLongPacket(cmd_id: u8, vc: u8, data: []const u8, low_power: bool) u16 {
        return ra8_mipi_dsi_send_long_packet(cmd_id, vc, data.ptr, @intCast(data.len), low_power);
    }

    pub fn readPacket(cmd_id: u8, vc: u8, param0: u8, param1: u8, rx: []u8) u16 {
        return ra8_mipi_dsi_read_packet(cmd_id, vc, param0, param1, rx.ptr, @intCast(rx.len));
    }

    pub fn enterUlps() u16 {
        return ra8_mipi_dsi_enter_ulps();
    }

    pub fn exitUlps() u16 {
        return ra8_mipi_dsi_exit_ulps();
    }

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_dsi_get_status(out_mask);
    }

    pub fn clearStatus(mask: u32) u16 {
        return ra8_mipi_dsi_clear_status(mask);
    }

    pub fn videoStop() u16 {
        return ra8_mipi_dsi_video_stop();
    }
};

pub const phy = struct {
    extern fn ra8_mipi_phy_init(cfg: ?*const PhyConfig) callconv(.c) u16;
    extern fn ra8_mipi_phy_deinit() callconv(.c) u16;
    extern fn ra8_mipi_phy_reset() callconv(.c) u16;
    extern fn ra8_mipi_phy_get_status(out_mask: ?*u32) callconv(.c) u16;
    extern fn ra8_mipi_phy_is_ldo_stable() callconv(.c) bool;
    extern fn ra8_mipi_phy_is_pll_locked() callconv(.c) bool;
    extern fn ra8_mipi_phy_wait_ready() callconv(.c) u16;
    extern fn ra8_mipi_phy_set_lane_count(count: u8) callconv(.c) u16;
    extern fn ra8_mipi_phy_get_lane_count() callconv(.c) u8;
    extern fn ra8_mipi_phy_get_state() callconv(.c) u8;

    pub fn init(cfg: *const PhyConfig) u16 {
        return ra8_mipi_phy_init(cfg);
    }

    pub fn deinit() u16 {
        return ra8_mipi_phy_deinit();
    }

    pub fn reset() u16 {
        return ra8_mipi_phy_reset();
    }

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_phy_get_status(out_mask);
    }

    pub fn isLdoStable() bool {
        return ra8_mipi_phy_is_ldo_stable();
    }

    pub fn isPllLocked() bool {
        return ra8_mipi_phy_is_pll_locked();
    }

    pub fn waitReady() u16 {
        return ra8_mipi_phy_wait_ready();
    }

    pub fn setLaneCount(count: u8) u16 {
        return ra8_mipi_phy_set_lane_count(count);
    }

    pub fn getLaneCount() u8 {
        return ra8_mipi_phy_get_lane_count();
    }

    pub fn getState() u8 {
        return ra8_mipi_phy_get_state();
    }
};

test "mipi facade exposes csi, dsi, and phy namespaces" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(csi, "getStatus"));
    try std.testing.expect(@hasDecl(dsi, "sendLongPacket"));
    try std.testing.expect(@hasDecl(phy, "waitReady"));
}
